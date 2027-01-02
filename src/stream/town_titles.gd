extends RefCounted

# Job titles with duties (design/TOWN_ROOT_CAUSES_PLAN.md R1, slice 3; Dave 30 Dec 2026: "Loggers should be logging ... Roadbuilders should be
# building roads. Miners should be gathering all the stone ..."; R-NPC-JOB-SETS: one set per job title). The town's workers hold one title
# each: road builder, logger or builder (the miners keep their own role). Tom sets the titles toward the staff shares (titles.shares while the
# main roads are open, titles.shares_after once they are built), the fill order first: with few workers each title gets 1 before any gets 2.
# A worker takes the orders of his own title's duties while his title has work on the board; only then does he help another title.
# Orders no title owns (the morning tools, the fire's fuel, the centre clearing) are anyone's.
#
# rec["title"]: "road", "logger" or "builder". The NPC's role shows as "worker:<title>" on the name plate (data/npcs/job_titles.json).
# Static funcs on the town (server_town.gd calls tick once a town tick and skip in _take_order).

const DUTY := {"road": "road", "path": "road", "log": "logger", "cart": "logger", "haul": "logger", "gather": "logger",
	"build": "builder", "lot": "builder", "yard": "builder", "drop": "builder"}

static var _work_memo: Dictionary = {}   # town id -> {"at": game seconds, "work": {title: true}}: once a game moment, not once an order
static var _open_memo: Dictionary = {}  # town id -> {"at": game seconds, "open": bool}: roads_open once a game moment
static var _shown: Dictionary = {}       # town id -> true: the titles are on the NPCs' name plates since this server start


static func _tc(town) -> Dictionary:
	return town.cfg.get("titles", {})


static func on(town) -> bool:
	return bool(_tc(town).get("on", false))


# The haulers' own vehicles: built by the loggers who drag them (Lane A e06d849a: the log sleigh, laid d2, stood only d7 behind the one
# builder's works, so no softwood was hauled d4-d7).
const LOGGER_WORKS := ["sleigh", "donkey_sleigh", "horse_sleigh", "handcart"]


static func duty_of(job: Dictionary) -> String:
	if str(job.get("kind", "")) == "build" and LOGGER_WORKS.has(str(job.get("works", ""))):
		return "logger"

	if bool(job.get("bridge", false)):
		return "road"   # a road's bridge: the road builders whose road waits on it (review 29a1e803 #7)

	return str(DUTY.get(str(job.get("kind", "")), ""))


# The road builders keep their share while a road can be worked: the main roads, and Sea Lane once it opens (Lane A e06d849a: all 4 road
# builders were made builders after Mountain Rd, and Sea Lane got 0 of 11 pieces).
static func roads_open(town, t: Dictionary) -> bool:
	var memo: Dictionary = _open_memo.get(str(t["id"]), {})

	if float(memo.get("at", -1.0)) == town._now():
		return bool(memo["open"])   # once a game moment (review 29a1e803 #14: each waiting piece reads the road stage again)

	var open: bool = _roads_open(town, t)
	_open_memo[str(t["id"])] = {"at": town._now(), "open": open}
	return open


static func _roads_open(town, t: Dictionary) -> bool:
	if town._road_stage(t) in ["plan", "fresh", "mountain"]:
		return true

	for job in t.get("jobs", []):   # a road piece not done and not held back (worked by others counts: no swap each time one is taken)
		if duty_of(job) == "road" and str(job.get("state", "")) != "done" and not bool(job.get("rocks_only", false)) and not bool(job.get("parked", false)) and not bool(job.get("mend", false)) and not town._waits_for_roads(t, job):
			return true   # a mend order (town_road_mend.gd) does not bring the road titles back

	return false


# The workers who hold a title: the town's own (not a player's hire), in hiring order.
static func workers(town, t: Dictionary) -> Array:
	return (t.get("staff", []) as Array).filter(func(id): return str(town.staff.get(str(id), {}).get("role", "")) == "worker" and not town.hire.hired(town.staff.get(str(id), {})))


# Once a town tick: the titles again on a new day or when the workers change.
static func tick(town, t: Dictionary) -> void:
	if not on(town):
		return

	var ids: Array = workers(town, t)

	if not _shown.has(str(t["id"])) and town.npcs != null:
		_shown[str(t["id"])] = true   # a restart adds the NPCs with their role only: their titles again

		for id in ids:
			if town.staff[str(id)].has("title") and town.npcs.npcs.has(str(id)):
				town.npcs.npcs[str(id)]["role"] = "worker:" + str(town.staff[str(id)]["title"])

	var key: String = "%d:%d:%s" % [town._day(town._now()), ids.size(), roads_open(town, t)]

	if str(t.get("titles_key", "")) != key:
		if not str(t.get("titles_key", "")).begins_with("%d:" % town._day(town._now())):
			loose_log(town, t)   # once a day: what the loggers and the stone haul still owe

		t["titles_key"] = key
		assign(town, t, ids)


# The loose goods the town's work left (root-cause R2): road pieces whose felled logs still wait for the loggers' haul, and roadside stone
# heaps not yet in a stone haul. {"log_hauls": n, "stone_heaps": n}; logged once a day (the 7-day run reads it).
static func loose(t: Dictionary) -> Dictionary:
	var hauls: int = 0

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "haul" and str(job.get("state", "")) != "done":
			hauls += 1

	return {"log_hauls": hauls, "stone_heaps": (t.get("stone_piles", {}) as Dictionary).size()}


static func loose_log(town, t: Dictionary) -> void:
	var l: Dictionary = loose(t)
	town._log(t, "Tom: loose goods: %d log hauls open, %d stone heaps by the roads" % [int(l["log_hauls"]), int(l["stone_heaps"])])


# How many of each title for n workers: the fill order one each first (n permitting), then the rest by the largest share short.
static func targets(town, t: Dictionary, n: int) -> Dictionary:
	var tc: Dictionary = _tc(town)
	var shares: Dictionary = tc.get("shares", {}) if roads_open(town, t) else tc.get("shares_after", {})
	var out: Dictionary = {}

	for title in tc.get("fill", ["builder", "road", "logger"]):
		if float(shares.get(title, 0.0)) > 0.0:
			out[title] = 0

	var left: int = n

	for title in out:
		if left > 0:
			out[title] = 1
			left -= 1

	while left > 0:
		var best: String = ""
		var gap: float = -INF

		for title in out:
			var g: float = float(shares[title]) * float(n) - float(out[title])

			if g > gap:
				gap = g
				best = title

		out[best] = int(out[best]) + 1
		left -= 1

	return out


# Tom's titles: a worker keeps his title while it is not over its count; the last hired of a title over its count, and anyone without one,
# take the title most short.
static func assign(town, t: Dictionary, ids: Array) -> void:
	var want: Dictionary = targets(town, t, ids.size())
	var have: Dictionary = {}

	for title in want:
		have[title] = 0

	var moves: Array = []

	for id in ids:
		var title: String = str(town.staff.get(str(id), {}).get("title", ""))

		if have.has(title) and int(have[title]) < int(want[title]):
			have[title] = int(have[title]) + 1
		else:
			moves.append(id)

	var said: Array = []

	for id in moves:
		var best: String = ""

		for title in want:
			if int(have[title]) < int(want[title]) and (best == "" or int(want[title]) - int(have[title]) > int(want[best]) - int(have[best])):
				best = title

		if best == "":
			continue

		have[best] = int(have[best]) + 1
		var rec: Dictionary = town.staff[str(id)]

		if str(rec.get("title", "")) != best:
			rec["title"] = best
			said.append("%s %s" % [str(rec.get("name", id)), str(_tc(town).get("said", {}).get(best, best))])

			if town.npcs != null and town.npcs.npcs.has(str(id)):
				town.npcs.npcs[str(id)]["role"] = "worker:" + best   # the name plate (job_titles.json)

			for job in t.get("jobs", []):
				if (job.get("workers", []) as Array).has(str(id)) and duty_of(job) != "" and duty_of(job) != best:
					town._put_down(t, job, str(id), "a new title")   # a new job set (R-NPC-JOB-SETS): he swaps at once

	if not said.is_empty():
		town._dirty = true
		town._log(t, "Tom: titles: %s" % ", ".join(said))

		if town.roster_changed.is_valid():
			town.roster_changed.call()


# In _take_order: true when this worker leaves this order to its own title (Dave: a logger does no other duty while his list has work; each
# title the same). A worker with no title, an order no title owns, or a title with nothing on the board: false.
static func skip(town, t: Dictionary, rec: Dictionary, job: Dictionary) -> bool:
	if not on(town) or str(rec.get("role", "")) != "worker" or not rec.has("title"):
		return false

	var duty: String = duty_of(job)

	if duty == "logger" and str(rec["title"]) == "logger" and str(job.get("kind", "")) == "log":
		return has_work(town, t, "loose")   # felling waits while felled logs lie loose (Dave 30 Dec 2026; Lane A f203b5eb: felling all day d4-d7, 59 hauls open)

	if duty == "" or duty == str(rec["title"]) or crew_seat(town, rec, job) or (bool(job.get("mend", false)) and not roads_open(town, t)):   # a mend after the roads: any free hand, at its prio
		return false   # an early works' or building crew's hands come from any title (the day-2 smithy crew of 2; review 29a1e803 #7)

	return has_work(town, t, str(rec["title"]))


# Loose-goods work of the loggers: a road-log haul, a sleigh run, or a hauling vehicle to build. It goes before new felling.
static func loose_job(job: Dictionary) -> bool:
	var kind: String = str(job.get("kind", ""))
	return (kind in ["haul", "cart"] and not bool(job.get("stone_haul", false))) or (kind == "build" and LOGGER_WORKS.has(str(job.get("works", ""))))


# Felled logs that lie loose: a loose-goods order that is not a vehicle to build. Only these hold the felling (Dave 30 Dec 2026: the felled
# trees in first). Lane A 28f70c68: the handcart and the 2nd and 3rd log sleighs held it d5-d7, 0 softwood felled in 7 days, the sawyer idle.
static func loose_logs(job: Dictionary) -> bool:
	return loose_job(job) and str(job.get("kind", "")) != "build"


# The take prio of a loose-goods order with titles on: titles.loose_prio (below the felling's prio); -1 for other orders (BuildOrder.take_prio).
static func loose_prio(town, job: Dictionary) -> int:
	if not on(town) or not loose_job(job):
		return -1

	return mini(int(job.get("prio", 0)), int(_tc(town).get("loose_prio", 40)))


# A crew order's seat for this worker: a free seat (BuildOrder.crew_wants), or the seat he holds already (the crew counts him; interdiff
# review 0721b402: he dropped the last seat as soon as he took it).
static func crew_seat(town, rec: Dictionary, job: Dictionary) -> bool:
	var others: Dictionary = job.duplicate()
	others["workers"] = (job.get("workers", []) as Array).filter(func(w): return str(w) != str(rec.get("id", "")))   # a seat for him with him not counted: a surplus helper holds none
	return preload("res://src/stream/build_order.gd").crew_wants(town, others)


# skip, and the order put down when he holds it (ServerTown._take_order: one line there).
static func skip_put(town, t: Dictionary, rec: Dictionary, job: Dictionary, id: String) -> bool:
	if not skip(town, t, rec, job):
		return false

	if (job.get("workers", []) as Array).has(id):
		town._put_down(t, job, id, "his own title has work")

	return true


# Whether a title has an order on the board that can be worked now (claimable, not held for the roads).
static func has_work(town, t: Dictionary, title: String) -> bool:
	var now: float = town._now()
	var memo: Dictionary = _work_memo.get(str(t["id"]), {})

	if float(memo.get("at", -1.0)) != now:
		var work: Dictionary = {}

		for job in t.get("jobs", []):
			var duty: String = duty_of(job)

			if duty == "" or (work.has(duty) and (work.has("loose") or not loose_logs(job))):
				continue

			if town._claimable(t, job) and not town._waits_for_roads(t, job):
				work[duty] = true

				if loose_logs(job):
					work["loose"] = true   # felled logs lie loose (skip: the felling waits)

		memo = {"at": now, "work": work}
		_work_memo[str(t["id"])] = memo

	return (memo["work"] as Dictionary).has(title)

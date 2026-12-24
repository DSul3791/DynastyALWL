extends RefCounted

# Testing only (--dev-town-hamlet, Lane A; growth job G4, /mnt/project-files/growth-past-hamlet/G4_SIM_JOB.md): a new town reaches the hamlet
# fast, with real buildings. Normal play never passes the flag. What it does, once a town, while the town is a settlement:
# 1. Pax lays out the town hall, then the inn, as in normal play (_place_plan: lot cleared and levelled by the crew, real plan pieces), but
#    without waiting for the main roads (their lot orders carry dev_seed, so _waits_for_roads lets them through).
# 2. When a plan is laid out (state "build"), every site of it is filled at once with the goods it needs, from nothing (the one shortcut), and
#    the works stands: as the build order's end (works list, state "built", the order done).
# 3. With both standing, Tom hires workers up to the hamlet's residents; the funds are topped up to FUNDS_DAYS days of wages; the town is a
#    hamlet (stage, circle) and the seed is done (t.dev_seeded). From there the town grows by the normal rules.
# The hamlet's other gates (10 buildings, Tom's upgrade gate) are not waited for: G4 measures from the hamlet on.

const WORKS := ["town_hall", "inn"]
const FILL_MS := 4.0   # site fills a tick (as works[w].place_ms)
const LOT_PRIO := -1   # the seeded lots first: the lowest prio wins (take_order), and the centre paths have prio 0; the camp and tools orders are taken before any prio
const FUNDS_DAYS := 5   # days of wages in the funds when the town becomes a hamlet (as growth.hire_days)

var _host: WeakRef
var town:   # ServerTown
	get:
		return _host.get_ref()


func _init(host) -> void:
	_host = weakref(host)


# Each tick of the planner (ServerTown.tick, plan_now), for each town, when ServerTown.dev_hamlet is set.
func tick(t: Dictionary) -> void:
	if bool(t.get("dev_seeded", false)) or int(t.get("stage", 0)) >= 1 or town.items == null or not t.has("centre") or t.get("hall") == null:
		return

	var prev: String = ""

	for w in WORKS:
		if not t.has(w) and (prev == "" or str(t.get(prev, {}).get("state", "")) == "built"):
			t[w] = {"state": "site"}   # Pax lays it out on his next building step (normal flow), roads done or not
			town._log(t, "Dev seed: Pax lays out %s now" % str(town.cfg.get("works", {}).get(w, {}).get("name", w)))
			town._dirty = true

		for job in t.get("jobs", []):
			if str(job.get("id", "")).begins_with("%s_%s_lot" % [t["id"], w]) and not job.has("dev_seed"):
				job["dev_seed"] = true   # its lot is cleared and levelled before the roads are done
				job["prio"] = LOT_PRIO   # and before the paths and roads (Lane A #3016 smoke 2: the lot stood open while the crew laid paths)
				town._dirty = true

		if str(t.get(w, {}).get("state", "")) == "build":
			_fill(t, w)

		prev = w

	if str(t.get(WORKS.back(), {}).get("state", "")) == "built":
		_to_hamlet(t)


# Every site of works w's build order gets its needs from nothing, FILL_MS a tick; all filled: the works stands.
func _fill(t: Dictionary, w: String) -> void:
	var job: Dictionary = {}

	for j in t.get("jobs", []):
		if str(j.get("id", "")) == "%s_%s_build" % [t["id"], w]:
			job = j

	if job.is_empty():
		return

	var ids: Array = [int(job["site"])]

	for store in ["sites", "waiting", "left_out"]:   # builders who claimed it after the roads were done may have set sites aside (review)
		if job.get(store) is Array:
			for s in job[store]:
				ids.append(int(s[0]))

	var until: int = Time.get_ticks_usec() + int(FILL_MS * 1000.0)

	for id in ids:
		var need: Dictionary = town.items.crew_site_needs(id)

		for row in need.get("needs", []):
			town.items.crew_site_add(id, str(row[0]), int(row[1]))

		if Time.get_ticks_usec() > until:
			return   # the rest next tick

	for id in ids:
		if town.items.crew_site_needs(id).has("needs"):
			if not job.has("dev_short"):
				job["dev_short"] = true
				town._log(t, "Dev seed: a site of %s takes no more goods (%s); tried again each tick" % [str(job.get("name", w)), str(town.items.crew_site_needs(id)["needs"])])

			return

	var works: Array = t.get("works", [])

	if not works.has(w):
		works.append(w)

	t["works"] = works
	t[w]["state"] = "built"
	town._finish(t, job, "Dev seed: %s stands" % str(job.get("name", w)))
	town._dirty = true


# Tom hires up to the hamlet's residents, the funds hold FUNDS_DAYS days of wages, and the town is a hamlet.
func _to_hamlet(t: Dictionary) -> void:
	var stages: Array = town.cfg.get("expand", {}).get("stages", [])

	if stages.size() < 2:
		return

	var rows: Array = town._rows_of("worker")
	var hired: int = 0

	while not rows.is_empty() and town.growth.residents(t) < int(stages[1].get("residents", 0)):
		town._hire(t, (rows.back() as Dictionary).duplicate())
		hired += 1

	if hired > 0 and town.roster_changed.is_valid():
		town.roster_changed.call()

	t["funds_copper"] = maxi(int(t.get("funds_copper", 0)), town._wages_a_day(t) * FUNDS_DAYS)
	t["stage"] = 1
	t["radius_m"] = minf(maxf(float(stages[1].get("radius_m", t["radius_m"])), float(t["radius_m"])), float(t["reserve_m"]))
	t.erase("streets_full")
	t["street_i"] = 0
	t["dev_seeded"] = true
	town._log(t, "Dev seed: %s is now a hamlet (%d hired, funds %d copper); it grows by the normal rules from here" % [str(t["name"]), hired, int(t["funds_copper"])])
	town._dirty = true

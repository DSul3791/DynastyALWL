extends RefCounted

const TownRoute := preload("res://src/stream/town_route.gd")
const TownLots := preload("res://src/stream/town_lots.gd")

# A saved town's one-time live repairs (TOWN_PLAN_REVIEW.md problem 12; Dave 25 Dec 2026, one road; live 15950 Mountain Rd short of a lake).
# Static funcs on the town (server_town.gd keeps thin wrappers for _repair_live and _quarry_fix). Moved out of server_town.gd to keep its
# line count under tools/check_job_sets.py MAX_LINES.

static func _repair_live(town, t: Dictionary) -> void:
	preload("res://src/stream/town_camp.gd").ring_fix(town, t)   # once: the 20 benches round the camp fire (Dave 2 Jan 2027)
	preload("res://src/stream/town_camp.gd").old_benches_off(town, t)   # the ring built: the old camp benches go

	if not t.has("roads") or t.has("roads_todo"):
		return   # a new town: it plans the roads with the survey

	_repair_quarry(town, t)
	_repair_mountain(town, t)
	TownLots.repair_road_lots(town, t)   # live repair 5: unbuilt sites over a road, the admin's hall spot (Dave 27 Dec 2026)
	TownLots.relevel_lots(town, t)   # live repair 6: a lot's old flat pad blends into the land (Dave 1 Jan 2027)

	if t.has("repair_v1"):
		return   # done

	t["repair_v1"] = town._day(town._now())
	var moved: int = 0

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if town._on_account(rec) and int(rec.get("owed_copper", 0)) > 0:
			moved += int(rec["owed_copper"])
			rec["account_copper"] = int(rec.get("account_copper", 0)) + int(rec["owed_copper"])
			rec.erase("owed_copper")

	if moved > 0:
		town._log(t, "Tom put %d copper of wages owed onto the staff accounts" % moved)

	town._dirty = true


# Live repair 2 (Dave 25 Dec 2026, one road: the _rock_seek notes). Once, a saved town whose rock survey ran under the old rules (no rock_v2):
# its old Quarry Rd comes off the plan (its road orders, log hauls and mine orders, done or not: the track already laid stays on the ground),
# the old road's mine orders lose their fallback wait, and Pax surveys again near the mountains (rock_fix, then _quarry_fix).
static func _repair_quarry(town, t: Dictionary) -> void:
	if t.has("repair_v2") or bool(t.get("rock_v2", false)) or not town.cfg.has("quarry"):
		return

	t["repair_v2"] = town._day(town._now())
	var later: int = int(town.cfg.get("mining", {}).get("fallback_add", 100))
	var old: String = "%s_quarry" % t["id"]
	var dropped: int = (t["jobs"] as Array).size()
	t["jobs"] = (t["jobs"] as Array).filter(_not_old_quarry.bind(old))
	dropped -= (t["jobs"] as Array).size()
	t["roads"] = (t["roads"] as Array).filter(_not_quarry_road)

	for job in t["jobs"]:
		if bool(job.get("fallback", false)):
			job["prio"] = int(job["prio"]) - later
			job.erase("fallback")

	t.get("places", {}).erase("rock")
	t.erase("rock_done")
	t.erase("rock_run")
	t["rock_fix"] = true
	town._log(t, "Pax goes out to look for a pile of boulders near the mountains (%d old Quarry Rd orders off the plan)" % dropped)
	town._dirty = true


# Live repair 3 (live 15950, 25 Dec 2026: Mountain Rd stopped at a lake 543 m short of the mountains; repair 2's extension and the Quarry Rd
# branch found no way, so the branch was planned with one point and 0 pieces). Once, a saved town whose Mountain Rd ends short of its place:
# a road row with no piece comes off the plan, and Pax runs repair 2's step again (rock_fix: the survey, then _quarry_fix), now with the far
# way-round budget (roads.far_detour_x, far_detour_cells): Mountain Rd goes on round the water, then the boulder branch leaves it.
static func _repair_mountain(town, t: Dictionary) -> void:
	if t.has("repair_v3") or t.has("rock_fix"):
		return

	var places: Dictionary = t.get("places", {})
	var goal: String = "mountain" if places.has("mountain") and not t.has("rock_near") else "rock"
	var near: float = float(town.cfg.get("roads", {}).get("step_m", 25.0)) * 3.0
	var short: bool = false

	for r in t.get("roads", []):
		var pts: Array = r.get("points", [])

		if str(r.get("to", "")) == "mountain" and places.has(goal) and pts.size() >= 2 \
				and Vector2(float(pts.back()[0]), float(pts.back()[1])).distance_to(Vector2(float(places[goal][0]), float(places[goal][1]))) > near:
			short = true

	t["repair_v3"] = town._day(town._now())
	town._dirty = true

	if not short:
		return

	t["roads"] = (t["roads"] as Array).filter(func(r): return (r.get("points", []) as Array).size() >= 2)
	t["rock_fix"] = true
	town._log(t, "Pax goes out again to find a way for Mountain Rd round the water")


static func _not_old_quarry(job: Dictionary, old: String) -> bool:
	return not str(job.get("id", "")).begins_with(old + "_") and not str(job.get("id", "")).begins_with(old + "mine")


static func _not_quarry_road(road: Dictionary) -> bool:
	return str(road.get("to", "")) != "quarry"


# After the live repair's rock survey (rock_fix): Mountain Rd, where it ended short of the high ground (at an old rock field), goes on to the
# mountains (_extend_crossing, extend_any); then a pile found and no road passing it gets the Quarry Rd branch (key "quarry", the rock road's
# rank). The miners mine along it (_mountain_road gives Quarry Rd first); the other open mine orders move mining.fallback_add (100) later,
# so they wait behind Quarry Rd's (review #3074).
static func _quarry_fix(town, t: Dictionary) -> void:
	if TownRoute.pending(town, "%s_quarry" % str(t["id"])):
		return   # Pax surveys Quarry Rd's ground (survey_tick); rock_fix stays, the plan comes once it ends (review of #3102)

	t.erase("rock_fix")
	town._dirty = true
	var places: Dictionary = t.get("places", {})
	var near: float = float(town.cfg.get("roads", {}).get("step_m", 25.0)) * 3.0

	for r in t.get("roads", []):
		var pts: Array = r.get("points", [])

		var goal: String = "mountain" if places.has("mountain") and not t.has("rock_near") else "rock"   # no high ground: the rock road goes to the boulders

		if str(r.get("to", "")) == "mountain" and places.has(goal) and pts.size() >= 2 \
				and Vector2(float(pts.back()[0]), float(pts.back()[1])).distance_to(Vector2(float(places[goal][0]), float(places[goal][1]))) > near:
			r["cross_tried"] = false
			r["extend_any"] = true   # it went to an old rock field: on to the mountains

	for _k in (t.get("roads", []) as Array).size():
		town._extend_crossing(t)   # one road a call

	var waits: bool = (t.get("roads", []) as Array).any(func(r): return r.has("extend_any"))   # review of #3102: the way on waits for Pax's survey

	if waits or TownRoute.pending(town, "%s_quarry" % str(t["id"])):
		t["rock_fix"] = true   # again next tick (the survey goes on in survey_tick); Quarry Rd leaves the extended Mountain Rd, not its old end
		return

	town._mark_beyond(t)

	var has_branch: bool = (t.get("roads", []) as Array).any(func(r): return str(r.get("to", "")) == "quarry")   # review #3102: never a second Quarry Rd
	var tries: bool = not has_branch and places.has("rock") and t.has("centre")
	TownRoute.timed_out = false   # set again only by this plan (_plan_road can stop before it routes)
	var planned: bool = tries and town._plan_road(t, "quarry")

	if TownRoute.timed_out and not planned:
		t["rock_fix"] = true   # Pax surveys Quarry Rd's ground first
		return

	if not planned:
		var mines: bool = (t.get("jobs", []) as Array).any(func(j): return str(j.get("kind", "")) == "mine" and not bool(j.get("early", false)))

		if t.has("mining") and not mines:   # review #3102: mining was planned on a road of 0 pieces; plan_mining starts it again
			t.erase("mining")
			t.erase("mining_end")

		return

	t.erase("mining_end")   # review #3079: the old Quarry Rd's mine orders went this morning; the branch's come now

	var road: Dictionary = t["roads"].back()
	town._log(t, "Pax: %s to the rock field, %d pieces" % [str(road["name"]), (road["points"] as Array).size() - 1])

	if t.has("mining"):
		town._plan_mining_on(t, road, 0)
		var later: int = int(town.cfg.get("mining", {}).get("fallback_add", 100))

		for job in t["jobs"]:   # review #3074: the miners work Quarry Rd first; the old rock road's open mine orders wait behind it as a fallback
			if str(job.get("kind", "")) == "mine" and not bool(job.get("early", false)) and not str(job["id"]).begins_with("%s_quarrymine" % t["id"]) and str(job.get("state", "")) != "done" and not bool(job.get("fallback", false)):
				job["prio"] = int(job["prio"]) + later
				job["fallback"] = true


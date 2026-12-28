extends RefCounted
# Pax's survey for the nearest boulder field (Dave 28 Dec 2026: "the first thing we do is we find the nearest Boulderfield to the camp";
# "I would draw straight line from the camp to the first patch of boulders that I found And I would stay in between the rivers ... so I
# didn't have to make a bridge"; "Go ahead and build it"). It replaces the rings round the mountains (Dave 25 Dec 2026) for a new survey.
# Pax rings out from the flag, quarry.ring_m apart, out to quarry.max_m, a probe every quarry.probe_m round each ring, one probe a tick.
# A probe asks the world for a real pile of boulders (crew_rock_field: quarry.field_min boulders or more within quarry.cluster_m) within
# quarry.field_m. A pile counts only when the straight line from the flag to it crosses no water (a read every quarry.line_step_m): no
# bridge. Pax ends the ring and keeps the nearest pile; a pile a later ring can still beat (a probe reaches field_m past its ring) waits
# for that ring. The pile is places.rock, t.rock_near is set, and Mountain Rd goes straight to it (server_town _plan_road; own_road).
# No dry pile within max_m: the nearest pile past water (thread pick: a bridge, Dave's "simple bridge" for later fields). None at all:
# Mountain Rd goes to the high ground as before. A town in the live repair (t.rock_fix) keeps the older survey (server_town _rock_seek).
# Later fields (Dave 28 Dec 2026, not built yet): a branch off a road, a simple bridge if needed; a tunnel only where a road is too steep
# or a mountain is in the way, late in the game, fully braced, two wagons wide, a gentler slope. Static, no state of its own:
# t.rock_run {"v": 3, "ring", "k", "best", "n", "wet", "wet_n"} records the survey.


static func seek(town, t: Dictionary) -> bool:
	var qc: Dictionary = town.cfg.get("quarry", {})
	var places: Dictionary = t.get("places", {})

	if qc.is_empty() or town.items == null or not town.items.has_method("crew_rock_field") or places.has("rock") or bool(t.get("rock_done", false)):
		return true

	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var run: Dictionary = t.get("rock_run", {})

	if int(run.get("v", 0)) != 3:
		run = {"v": 3, "ring": 1, "k": 0}   # new, or a run of the older survey: from the first ring (review)

	var ring_m: float = float(qc.get("ring_m", 80.0))
	var r: float = ring_m * float(run["ring"])
	var top: float = float(qc.get("max_m", 1000.0))

	if r > top and not run.has("best"):
		if run.has("wet"):
			run["best"] = run["wet"]
			run["n"] = run["wet_n"]
			return _found(town, t, run, false)

		t["rock_done"] = true
		t["rock_v2"] = true
		t.erase("rock_run")
		town._log(t, ("Pax found no pile of boulders within %d m; Mountain Rd goes to the high ground" if places.has("mountain") else "Pax found no pile of boulders within %d m; no rock road") % int(top))
		town._dirty = true
		return true

	var n: int = maxi(ceili(TAU * r / float(qc.get("probe_m", 80.0))), 6)
	var at: Vector2 = from + Vector2.from_angle(TAU * float(run["k"]) / float(n)) * r
	var found: Dictionary = {}

	if r <= top:   # a probe across water may still find a pile on the camp side (review): only the line to the pile counts
		found = town.items.crew_rock_field(town._v3(at), float(qc.get("field_m", 50.0)), float(qc.get("cluster_m", 16.0)), int(qc.get("field_min", 10)), town._v3(from))

	if found.has("wait"):
		t["rock_run"] = run
		return false   # the ground there is being laid out: the same probe next tick

	if found.has("pos"):
		var p: Vector3 = found["pos"]
		var d: float = from.distance_to(Vector2(p.x, p.z))

		if not dry_line(town, from, Vector2(p.x, p.z)):
			if not run.has("wet") or d < float(run["wet"][2]):
				run["wet"] = [p.x, p.z, d]
				run["wet_n"] = int(found.get("n", 0))
		elif not run.has("best") or d < float(run["best"][2]):
			run["best"] = [p.x, p.z, d]
			run["n"] = int(found.get("n", 0))

	run["k"] = int(run["k"]) + 1

	if int(run["k"]) >= n or r > top:
		if run.has("best") and (float(run["best"][2]) <= r + ring_m - float(qc.get("field_m", 50.0)) or r > top):
			return _found(town, t, run, true)

		run["k"] = 0
		run["ring"] = int(run["ring"]) + 1

	t["rock_run"] = run
	town._dirty = true
	return false


# True when the straight line a to b crosses no water: a read every quarry.line_step_m.
static func dry_line(town, a: Vector2, b: Vector2) -> bool:
	var step: float = float(town.cfg.get("quarry", {}).get("line_step_m", 5.0))
	var steps: int = maxi(ceili(a.distance_to(b) / step), 1)

	for i in steps + 1:
		if town._wet(a.lerp(b, float(i) / float(steps))):
			return false

	return true


static func _found(town, t: Dictionary, run: Dictionary, dry: bool) -> bool:
	var places: Dictionary = t.get("places", {})
	places["rock"] = run["best"]
	t["places"] = places
	t["rock_done"] = true
	t["rock_v2"] = true
	t["rock_near"] = true
	t.erase("rock_run")
	town._log(t, "Pax found the nearest pile of boulders (%d) %d m from the camp at %d, %d; Mountain Rd goes straight there%s" % [int(run.get("n", 0)),
			int(run["best"][2]), int(run["best"][0]), int(run["best"][1]), "" if dry else ", over the water"])
	town._dirty = true
	return true


# True when Mountain Rd must have its own road to the nearest pile although an earlier main road lies within roads.same_way_deg of it
# (review: a pile 20 degrees off River Rd got no road at all): t.rock_near, and no main road passes within 3 road steps of the pile.
static func own_road(town, t: Dictionary, key: String) -> bool:
	if key != "mountain" or not t.has("rock_near") or not t.get("places", {}).has("rock"):
		return false

	var rock: Vector2 = Vector2(float(t["places"]["rock"][0]), float(t["places"]["rock"][1]))
	var near_m: float = float(town.cfg.get("roads", {}).get("step_m", 25.0)) * 3.0

	for road in t.get("roads", []):
		for p in road.get("points", []):
			if Vector2(float(p[0]), float(p[1])).distance_to(rock) <= near_m:
				return false

	return true


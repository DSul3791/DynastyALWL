extends RefCounted

const TownSoftwood := preload("res://src/stream/town_softwood.gd")

const SurveyLine := preload("res://src/shared/survey_line.gd")

# The logger's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined). Static functions; `town` is the
# ServerTown node. Moved out of server_town.gd as it was (no rule change).
# The loggers' section routine (Dave 21 Dec 2026: "the loggers work in sections. they cut down all the trees they are allowed to cut. then
# they remove the stumps. then they clean up all the branches sticks seeds and leaves and take them to the storage yard. then they plant the
# seeds in a tight grid. then they move to the next section. when the trees grow back they recut the first section... when there are no more
# sections Pax assigns them a new area"). A section is one log order (a road piece, both sides). Thread picks, open to Dave: the grid is
# logging.plant_grid_m (4 m) round each spot a tree stood, out of the road's clear strip; the seeds the litter held go in first, the rest go to the
# yard; the order rests until logging.regrow_days, then reopens (its haul order too).

# One logger step: the next tree down, then its logs on this piece's roadside pile on the tree's side (logging.pile_out_m from the middle
# line, one pile per log kind, each a long run along the road; a full pile or another kind starts a row further out). The piece is done after logging.empty_tries steps find no tree.
static func _log_step(town, t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = town.cfg.get("logging", {})

	if str(job.get("phase", "fell")) == "clean":
		return _clean_step(town, t, job)

	if str(job.get("phase", "fell")) == "plant":
		return _plant_step(town, t, job)

	if job.has("carry") and bool(town.items.crew_log_drop(town._seg(job))):
		return false   # the felled tree's logs come down: a step of its own (Lane A #2706: fell and lay took up to 103 ms)

	if job.has("carry"):
		var c: Array = job["carry"]
		job.erase("carry")
		_log_carry(town, t, job, Vector3(float(c[0]), float(c[1]), float(c[2])), float(c[3]))   # the last tree's logs: a step of its own
		return false

	var seg: Dictionary = town._seg(job)
	var a2: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b2: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var may: Callable = func(info: Dictionary) -> bool: return town._may_cut(info) and TownSoftwood.log_ok(job, str(info.get("name", ""))) and town._in_strip(a2, b2, Vector2(info["position"].x, info["position"].z))   # a softwood spoke: softwood only (town_softwood.gd)
	var tree: Dictionary = town.items.crew_log_fell(seg, float(job.get("strip_m", lc.get("strip_m", 120.0))), may, town._blow_tool_id(job), float(lc.get("blows_a_step", 3.0)))   # his own axe, by the player's chop (NPC same rules, Dave 23 Dec 2026)

	if tree.has("listed") or tree.has("no_tool"):
		return false   # this step listed the trees round the piece, or looked at many it may not cut: the felling goes on next step

	if tree.has("chopping"):
		var at_tree: Vector3 = tree["pos"]
		job["at"] = [snappedf(at_tree.x, 0.1), snappedf(at_tree.z, 0.1)]   # he stands at the tree he chops
		job["chop"] = float(tree.get("work", 0.0))   # the work on it so far: each blow is progress for Tom's crew check (S8)
		return false

	if tree.is_empty():
		if (seg.get("chunks", {}) as Dictionary).is_empty():
			return false   # no flora chunk here is made yet (no player near): not counted, the piece waits

		job["empty"] = int(job.get("empty", 0)) + 1   # a flora chunk made later lists its trees on a later step

		if int(job["empty"]) >= int(lc.get("empty_tries", 3)):
			if bool(lc.get("cycle", false)) and int(job["felled"]) > 0:
				job["phase"] = "clean"   # the section's routine (Dave 21 Dec 2026): stumps out, the litter up, the seeds in
				town._log(t, "%s: %d trees felled; the stumps and the litter next" % [job["name"], int(job["felled"])])
				return false

			return town._finish(t, job, "%s done: %d trees felled" % [job["name"], int(job["felled"])])

		return false

	job["empty"] = 0
	job.erase("chop")
	job["felled"] = int(job["felled"]) + 1
	var at: Vector3 = tree["pos"]
	job["at"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1)]
	var stood: Array = job.get("stood", [])
	stood.append(job["at"])   # the replanting grid covers where the trees stood
	job["stood"] = stood
	job["carry"] = [at.x, at.y, at.z, float(tree["height"])]   # Lane A 19 Dec 2026: felling and piling in one step took up to 71 ms
	return false


# The stumps out, then the litter picked up: the tree seeds kept for the planting, the rest carried to the yard's goods piles.
static func _clean_step(town, t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = town.cfg.get("logging", {})

	if bool(job.get("deliver", false)):
		return false   # on the way to the yard with the litter

	var rows: Array = town.items.crew_pick_litter(town._seg(job), float(job.get("strip_m", lc.get("strip_m", 120.0))), int(lc.get("litter_a_step", 4)))
	var pack: Dictionary = job.get("pack", {})
	var seeds: Dictionary = job.get("seeds", {})

	for row in rows:
		if int(row[0]) <= 0:
			continue

		var id: String = town.items.town_item_id(int(row[0]))

		if town.items.tree_seed_species(id) != "":
			seeds[id] = int(seeds.get(id, 0)) + int(row[1])
		else:
			pack[str(int(row[0]))] = int(pack.get(str(int(row[0])), 0)) + int(row[1])

	job["pack"] = pack
	job["seeds"] = seeds

	if not rows.is_empty():
		return false

	if not t.has("yard"):
		pack.clear()   # no yard to carry it to: it stays where it lay (taken off the ground already; thread pick)

	if not pack.is_empty():
		job["phase_next"] = "plant"
		town._to_yard(job)   # plan() lays the pack on the goods piles on arrival
		return false

	job["phase"] = "plant"
	return false


# Up to logging.plant_a_step seeds go in on the grid round the spots the trees stood; the order rests once the seeds or the spots run out.
static func _plant_step(town, t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = town.cfg.get("logging", {})

	if not job.has("grid"):
		job["grid"] = _plant_grid(town, t, job)

	var grid: Array = job["grid"]
	var seeds: Dictionary = job.get("seeds", {})
	var n: int = int(lc.get("plant_a_step", 4))

	while n > 0 and not grid.is_empty() and not seeds.is_empty():
		var kind: String = str(seeds.keys()[0])
		var p: Array = grid.pop_back()

		if town.items.crew_plant_tree(kind, Vector2(float(p[0]), float(p[1]))):   # refused near a path (R-NPC-TOWN-PLANT-PATHS): the seed is kept
			job["planted"] = int(job.get("planted", 0)) + 1
			job["at"] = p
			seeds[kind] = int(seeds[kind]) - 1

			if int(seeds[kind]) <= 0:
				seeds.erase(kind)

		n -= 1

	if not grid.is_empty() and not seeds.is_empty():
		return false

	job.erase("grid")
	job.erase("stood")

	if not seeds.is_empty() and t.has("yard"):
		var pack: Dictionary = {}

		for kind in seeds:
			pack[str(town.items.town_item_number(kind))] = int(seeds[kind])   # the seeds left over go to the yard

		job.erase("seeds")
		job["pack"] = pack
		job["phase_next"] = "rest"
		town._to_yard(job)
		return false

	return _rest(town, t, job)


# The section is done: it rests until its trees grow back (_routines reopens it).
static func _rest(town, t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = town.cfg.get("logging", {})
	job.erase("seeds")
	job["phase"] = "fell"
	job["regrow_at"] = town._now() + float(lc.get("regrow_days", 6.0)) * town.DAY_S
	town._segs.erase(str(job["id"]))   # the recut lists the piece afresh (the grown planted trees too)
	return town._finish(t, job, "%s done: %d trees felled, %d seeds planted; it grows back by day %d" % [job["name"], int(job["felled"]), int(job.get("planted", 0)), town._day(float(job["regrow_at"]))])


# The 4 m grid spots round the spots the trees stood (logging.plant_grid_m), outside the road's clear strip and on dry, non-sand ground.
static func _plant_grid(town, t: Dictionary, job: Dictionary) -> Array:
	var lc: Dictionary = town.cfg.get("logging", {})
	var g: float = float(lc.get("plant_grid_m", 4.0))
	var keep_off: float = float(lc.get("plant_off_road_m", 6.0))
	var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var seen: Dictionary = {}
	var out: Array = []
	var paths: Array = _path_lines(town, t, a, b, float(lc.get("strip_m", 120.0)) + g * 2.0 + PLANT_PATH_CLEAR_M + 4.0)

	for s in job.get("stood", []):
		for i in range(-1, 2):
			for j in range(-1, 2):
				var p: Vector2 = Vector2(snappedf(float(s[0]), g) + float(i) * g, snappedf(float(s[1]), g) + float(j) * g)

				if seen.has(p):
					continue

				seen[p] = true

				if SurveyLine.offset(a, b, p).x >= keep_off and not town._wet(p) and town._in_strip(a, b, p) and not town.growth.built_up(t, p) and not _near_path(paths, p):   # never on a street, a lot or a building's lot, nor within 3 m of a path
					out.append([p.x, p.y])

	return out


# R-NPC-TOWN-PLANT-PATHS (Dave 1 Jan 2027: "they should not plant trees withing 3m of any path"). Thread's reading: the 3 m counts from the
# path's edge; every town road and path line counts, built or only planned (a later road never runs through young trees). The built
# patches (also a player's paths) are checked again where the seed goes in (ServerItems.crew_plant_tree).
const PLANT_PATH_CLEAR_M := 3.0
const PATH_HALF_M := 1.25   # a path patch's brown reaches this far from its line (ServerItems.PATH_TRAMPLE_M; piece_look.gd)


# The town's road and path lines near the log order's line a-b (within `near` of it): [[a, b, keep], ...], keep = the distance from the line
# inside which no tree goes (the farthest lane, half a path, then PLANT_PATH_CLEAR_M). From the job board (road and path orders, done or
# not) and the planned main roads (t.roads points).
static func _path_lines(town, t: Dictionary, a: Vector2, b: Vector2, near: float) -> Array:
	var out: Array = []
	var lanes_m: Array = town.cfg.get("roads", {}).get("lanes_m", [0.0])

	for j in t.get("jobs", []):
		var kind: String = str(j.get("kind", ""))

		if (kind == "road" or kind == "path") and j.has("a") and j.has("b") and not bool(j.get("rocks_only", false)):
			_add_line(out, Vector2(float(j["a"][0]), float(j["a"][1])), Vector2(float(j["b"][0]), float(j["b"][1])), j.get("lanes", [0.0]), a, b, near)

	for road in t.get("roads", []):
		var pts: Array = road.get("points", [])

		for k in range(pts.size() - 1):
			_add_line(out, Vector2(float(pts[k][0]), float(pts[k][1])), Vector2(float(pts[k + 1][0]), float(pts[k + 1][1])), lanes_m, a, b, near)

	return out


static func _add_line(out: Array, p: Vector2, q: Vector2, lanes: Array, a: Vector2, b: Vector2, near: float) -> void:
	var cp: PackedVector2Array = Geometry2D.get_closest_points_between_segments(p, q, a, b)

	if cp[0].distance_to(cp[1]) > near:
		return   # far from this log order's strip

	var widest: float = 0.0

	for side in lanes:
		widest = maxf(widest, absf(float(side)))

	out.append([p, q, widest + PATH_HALF_M + PLANT_PATH_CLEAR_M])


static func _near_path(paths: Array, p: Vector2) -> bool:
	for line in paths:
		if SurveyLine.offset(line[0], line[1], p).x < float(line[2]):
			return true

	return false


static func _reopen_cart(_town, t: Dictionary, log_id: String) -> void:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "cart" and str(job.get("src", "")) == log_id and str(job["state"]) == "done":
			job.erase("done")
			job["state"] = "open"
			job["load"] = {}
			job["deliver"] = false


# No log order left to work: Pax plans the logging along the next main road not logged yet (Mountain Rd first, then the others in their
# order). None left: the loggers wait for the regrowth.
static func _more_logging(town, t: Dictionary) -> void:
	var done_roads: Array = t.get("logged_roads", [])

	for road in t.get("roads", []):
		if done_roads.has(str(road["name"])):
			continue

		var before: int = (t["jobs"] as Array).size()
		town._plan_logging_on(t, road, "_log_%s" % str(road["to"]))

		if bool(t.get("carting", false)):
			town._add_carts(t, (t["jobs"] as Array).slice(before))

		return


# The logs of a tree felled at `at` (its height `height`) onto this piece's roadside pile on the tree's side.
static func _log_carry(town, t: Dictionary, job: Dictionary, at: Vector3, height: float) -> void:
	var lc: Dictionary = town.cfg.get("logging", {})
	var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var along: Vector2 = (b - a).normalized()
	var left: bool = along.orthogonal().dot(Vector2(at.x, at.z) - a) >= 0.0
	var out: Vector2 = along.orthogonal() * (1.0 if left else -1.0)
	var side: String = "L" if left else "R"
	var piles: Dictionary = job["piles"]
	var order: Array = job["pile_order"]
	var counts: Dictionary = job.get("counts", {})
	job["counts"] = counts
	var spots: Dictionary = job.get("spots", {})   # pile key -> [x, z]: the haulers find the pile again (world ids change over a restart)
	job["spots"] = spots
	var cap: int = int(lc.get("pile_logs", 200))
	var rot: float = town._pile_rot(along, out)

	for row in town.items.crew_take_logs(at, height + float(lc.get("take_extra_m", 3.0)), int(lc.get("logs_a_tree", 60))):
		var left_n: int = int(row[1])
		town._credit_value(job, town.items.town_item_id(int(row[0])), left_n)

		while left_n > 0:
			var n: int = 0

			while int(counts.get("%s%d_%d" % [side, int(row[0]), n], 0)) >= cap:
				n += 1   # that pile is full (about 21 m long): the next row out

			var key: String = "%s%d_%d" % [side, int(row[0]), n]

			if not order.has(key):
				order.append(key)

			var put: int = mini(left_n, cap - int(counts.get(key, 0)))
			var slot: int = order.filter(func(o): return str(o).begins_with(side)).find(key)
			var spot: Vector2 = a + along * 0.5 + out * (float(lc.get("pile_out_m", 4.5)) + float(lc.get("row_m", 4.0)) * float(slot))
			piles[key] = town.items.crew_pile_logs(int(piles.get(key, -1)), town._v3(spot), int(row[0]), put, rot, str(t["id"]))
			spots[key] = [spot.x, spot.y]
			counts[key] = int(counts.get(key, 0)) + put
			left_n -= put
			t["logs_piled"] = int(t.get("logs_piled", 0)) + put

			if bool(job.get("softwood", false)) and ("table" in town.items) and town.items.table != null and town.items.table.is_softwood_log(int(row[0])):
				t["soft_logs"] = int(t.get("soft_logs", 0)) + put   # softwood logs felled on the spokes (town_softwood.gd hourly: a line a day)

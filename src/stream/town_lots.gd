extends RefCounted

const TownRoute := preload("res://src/stream/town_route.gd")
const LevelPlan := preload("res://src/shared/level_plan.gd")

# A building's lot: the levelling patches, and a one-time repair for lots laid over a road. Static funcs on the town (server_town.gd calls
# them in place, to keep its line count under tools/check_job_sets.py MAX_LINES).


# The lot job's patches and its level height: [patches, level_y, ok, why]. The lot box first, every yard_patch_m, at the box's mean ground
# height. Then, for a building (not the farm's field), the buffer round it by the one levelling rule (src/shared/level_plan.gd; Dave 1 Jan
# 2027 23:20Z, which replaces his 27 Dec "level at least 10 m past the building, feathered"): a patch [x, z, level_y, 2] for each 4 m square
# that holds a cell the rule changes. Each cell's own height is worked out when the crew comes to it (spot_plan). ok false: the rule
# refuses the spot (too steep for an 8 m buffer, or a road or building under the box); level_lot then sends Pax to the next spot.
static func level_patches(town, t: Dictionary, w: String, rect: Dictionary) -> Array:
	var dir: Vector2 = Vector2.from_angle(float(rect["dir"]))
	var side: Vector2 = dir.orthogonal()
	var centre: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var hl: float = float(rect["half_l"])
	var hw: float = float(rect["half_w"])
	var step: float = float(town.cfg.get("yard_patch_m", 4.0))
	var patches: Array = []
	var level_y: float = 0.0
	var u: float = -hl + step * 0.5

	while u < hl:
		var v: float = -hw + step * 0.5

		while v < hw:
			var at: Vector2 = centre + dir * u + side * v
			patches.append([at.x, at.y])
			level_y += _ground(town, at)
			v += step

		u += step

	level_y /= float(maxi(patches.size(), 1))

	if w == "farm":
		return [patches, level_y, true, ""]

	var job: Dictionary = {"id": "%s_%s_lot" % [t["id"], w], "rect": rect, "y": level_y}
	var plan: Dictionary = LevelPlan.targets(rect, level_y, _ground_fn(town), keep_fn(town, t, job, centre, hl + hw + 20.0, true), _lc(town))
	var squares: Dictionary = {}   # Vector2i -> true: the 4 m squares (in the box's frame) that hold a cell to change

	for sp in plan["spots"]:
		var d: Vector2 = LevelPlan.local(rect, Vector2(float(sp[0]), float(sp[1])))

		if LevelPlan.gap(rect, Vector2(float(sp[0]), float(sp[1]))) > 0.0:
			squares[Vector2i(floori((d.x + hl) / step), floori((d.y + hw) / step))] = true

	for key in squares:
		var at: Vector2 = centre + dir * (-hl + (float(key.x) + 0.5) * step) + side * (-hw + (float(key.y) + 0.5) * step)
		patches.append([at.x, at.y, snappedf(level_y, 0.01), 2])

	return [patches, level_y, bool(plan["ok"]), str(plan["why"])]


static func _lc(town) -> Dictionary:
	return town.cfg.get("lots", {})


static func _ground_fn(town) -> Callable:
	return _ground_xz.bind(town)


static func _ground_xz(x: float, z: float, town) -> float:
	return _ground(town, Vector2(x, z))


# keep_m for a lot's buffer (LevelPlan): how far a point is from the nearest road or path surface, another building's lot box, a placed
# piece (any building: coordinator 1 Jan 2027), a standing tree's trunk or the work yard; 0 on water. Read once for the area round `at`
# (radius r). plan (level_patches, whether Pax may take the spot): every piece counts, in the lot's own box too (#3277 review: a player's
# wall under a new lot refuses it as "kept"), and trunks do not (a tree at the box edge or in the buffer does not refuse a spot; the crew
# keeps off its foot). Not plan (the crew's spots, spot_plan and ring_want): trunks count, and a piece centred in the lot's own box does
# not (the building itself, or repair 6 would flatten its own buffer). The town camp (its fire and bench ring, camp.bench_m + 1.5 m round the
# founding stone) keeps its ground for the crew always (coordinator 2 Jan 2027: not changed after it stands); the pavilion goes over it
# (Dave 21 Dec 2026), so the camp's pieces do not refuse the pavilion's spot.
static func keep_fn(town, t: Dictionary, job: Dictionary, at: Vector2, r: float, plan: bool = false) -> Callable:
	var rows: Array = road_rows(town, t).filter(func(row): return Geometry2D.get_closest_point_to_segment(at, row[0], row[1]).distance_to(at) < float(row[2]) + r)
	var lots: Array = (t.get("jobs", []) as Array).filter(_other_lot.bind(str(job.get("of", job.get("id", ""))).get_slice("_lot", 0) + "_lot")).map(func(j): return j["rect"])

	if (t.get("yard", {}) as Dictionary).has("half_l"):
		lots.append(t["yard"])   # the work yard keeps its own levelling (r49: repair 6 would take it back to the generated ground)

	var items = town.get("items")
	var boxes: Array = []
	var camp: Array = []   # [centre, radius] of the town camp

	if t.has("camp") and (t.get("centre", {}) as Dictionary).has("stone"):
		camp = [Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1])), float(town.cfg.get("camp", {}).get("bench_m", 4.6)) + 1.5]

	var pavilion: bool = str(job.get("of", job.get("id", ""))).contains("_pavilion_lot")

	if items != null and items.has_method("crew_piece_boxes"):
		for b in items.crew_piece_boxes(Vector3(at.x, 0.0, at.y), r):
			var br: Dictionary = LevelPlan.box_rect(b)

			var bc: Vector2 = Vector2(float(br["x"]), float(br["z"]))

			if plan and pavilion and not camp.is_empty() and bc.distance_to(camp[0]) <= float(camp[1]):
				continue   # the camp's fire and benches under the pavilion

			if plan or not job.has("rect") or LevelPlan.gap(job["rect"], bc) > 0.0:
				if not boxes.has(br) and LevelPlan.gap(br, at) < r:   # near ones only, a stacked piece once (#3277 review: cost)
					boxes.append(br)

	var trunks: Array = []

	if items != null and not plan and items.has_method("_standing_trees"):
		for tree in items._standing_trees(Vector3(at.x, 0.0, at.y), r):
			var foot: Vector2 = Vector2((tree[0] as Vector3).x, (tree[0] as Vector3).z)

			if not job.has("rect") or LevelPlan.gap(job["rect"], foot) > 0.0:
				trunks.append(foot)   # a tree in the lot's own box is felled first (its tree rows): not kept (r49)

	return _keep_at.bind(town, t, rows, lots + boxes, trunks, [] if plan else camp)


static func _keep_at(p: Vector2, town, t: Dictionary, rows: Array, rects: Array, trunks: Array, camp: Array) -> float:
	var k: float = road_gap(town, t, p, rows)

	if not camp.is_empty():
		k = minf(k, p.distance_to(camp[0]) - float(camp[1]))

	for rect in rects:   # other lots, the yard, placed pieces
		k = minf(k, LevelPlan.gap(rect, p))

	for foot in trunks:   # none when planning
		k = minf(k, (foot as Vector2).distance_to(p) - 0.5)

	var wet: Variant = town.get("water_depth")

	if wet is Callable and (wet as Callable).is_valid() and float((wet as Callable).call(Vector3(p.x, _ground(town, p), p.y))) > 0.05:
		k = minf(k, 0.0)   # water keeps its height (coordinator 1 Jan 2027); shortcut: only the wet cell itself, its bank is not eased

	return k


# The lot's tree-clearing box: the lot box alone (Dave 1 Jan 2027: the buffer blends round trees and keeps their ground; before, the 10 m
# pad's trees were cleared).
static func clear_rect(_town, _w: String, rect: Dictionary) -> Dictionary:
	return rect


# A feather patch (the ring past the pad, whose trees are not cleared) with a standing tree on it is left as it is (coordinator pick 27 Dec
# 2026): levelling under a trunk would leave it hanging or buried. Read when the lot step comes to the patch, so the flora round it is made.
static func under_tree(town, p: Array) -> bool:
	if p.size() < 4 or int(p[3]) != 1 or town.items == null or not town.items.has_method("_standing_trees"):   # a saved lot's old feather patch (flag 1); the new buffer keeps trees per cell
		return false

	var r: float = float(town.cfg.get("yard_patch_m", 4.0)) * 0.5 + 1.0
	return not (town.items._standing_trees(Vector3(float(p[0]), float(p[2]), float(p[1])), r) as Array).is_empty()


static func _ground(town, at: Vector2) -> float:
	return float(town.ground_height.call(at.x, at.y)) if town.ground_height.is_valid() else 0.0


# Another building's lot order (not this building's own tries).
static func _other_lot(job: Dictionary, mine: String) -> bool:
	return str(job.get("kind", "")) == "lot" and job.has("rect") and not job.has("of") and not str(job.get("id", "")).begins_with(mine)   # a repair 6 order has its lot's own rect


# Whether a lot order's box holds point p (in the box's own frame).
static func _holds(job: Dictionary, p: Vector2) -> bool:
	var r: Dictionary = job["rect"]
	var d: Vector2 = (p - Vector2(float(r["x"]), float(r["z"]))).rotated(-float(r["dir"]))
	return absf(d.x) <= float(r["half_l"]) and absf(d.y) <= float(r["half_w"])


# Live repair 6 (Dave 1 Jan 2027, live 16815: "it has made some strange lump level out into the road"; the 10 m flat pad on a slope). Once, a
# saved town: each building's lot levelled under the old rule (a done lot order with a rect, not the farm's field) gets a mend order: the
# old ring out to lots.old_ring_m 18 m goes to the new buffer (LevelPlan), and past the buffer back to the generated ground. Roads, other
# lots, pieces and trunks keep their height (keep_fn), the box under the building is not touched, and max_cut_m holds each spot. No tree
# rows. Its id is "<town>_relevel<n>" (no works: BuildOrder.works_of gives "", so no building crew takes it) at lots.relevel_prio 480,
# after the building work (r49).
static func relevel_lots(town, t: Dictionary) -> void:
	if t.has("repair_v6"):
		return

	t["repair_v6"] = town._day(town._now())
	town._dirty = true
	var step: float = float(town.cfg.get("yard_patch_m", 4.0))
	var reach: float = float(_lc(town).get("old_ring_m", 18.0))
	var mends: Array = []

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "lot" or not job.has("rect") or str(job.get("state", "")) != "done" or str(job.get("id", "")).contains("_farm_lot"):
			continue

		var r: Dictionary = job["rect"]
		var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
		var centre: Vector2 = Vector2(float(r["x"]), float(r["z"]))
		var patches: Array = []
		var u: float = -float(r["half_l"]) - reach + step * 0.5

		while u < float(r["half_l"]) + reach:
			var v: float = -float(r["half_w"]) - reach + step * 0.5

			while v < float(r["half_w"]) + reach:
				var at: Vector2 = centre + dir * u + dir.orthogonal() * v

				if LevelPlan.gap(r, at) > 0.0 and LevelPlan.gap(r, at) < reach + step:
					patches.append([at.x, at.y, snappedf(float(job.get("y", 0.0)), 0.01), 3])

				v += step

			u += step

		mends.append({"id": "%s_relevel%d" % [t["id"], mends.size()], "of": str(job["id"]), "kind": "lot", "name": str(job.get("name", "a lot")), "rect": r, "clear": r,
			"rows": 0, "row": 0, "patches": patches, "i": 0, "y": float(job.get("y", 0.0)), "tries": 0, "prio": int(_lc(town).get("relevel_prio", 480)), "after": []})

	for m in mends:
		t["jobs"].append(m)
		town._order_ready(m)

	if not mends.is_empty():
		town._log(t, "Pax: %d lots levelled the old way get their ground blended in again" % mends.size())


# Live repair 5 (Dave 27 Dec 2026, live 15950: "these are a couple of the buildings pax planned and placed and they overlap onto the roads";
# "Really Pax should choose the town hall location"). Once, a saved town:
# 1. The hall spot an admin press set before Pax had his centre moves to Pax's hall site (the hall plan always goes there; the staff stand by it).
# 2. Each building laid out (state site with a lot, placing or build) whose lot reaches a road (the same test as _plan_spot) and has no piece
#    built goes off the ground: its blueprint sites (ServerItems.crew_site_remove), its build order and its lot orders. Pax plans it again at
#    the next spot. A building with a piece built, or a site that holds goods, stays as it is (the log names it).
static func repair_road_lots(town, t: Dictionary) -> void:
	if t.has("repair_v5"):
		return

	t["repair_v5"] = town._day(town._now())
	town._dirty = true
	_repair_hall(town, t)
	var works: Dictionary = town.cfg.get("works", {})

	for w in t.keys():
		if not works.has(w) or w in ["pavilion", "job_board", "town_hall"] or not (t[w] is Dictionary) or not str(t[w].get("state", "")) in ["site", "placing", "build"]:
			continue

		var wc: Dictionary = works[w]
		var rect: Dictionary = town._lot_rect(t, w)

		if rect.is_empty() or not town._lot_on_road(t, rect, float(wc.get("edge_clear_m", 3.0)), w == "warehouse" or w.begins_with("house_") or wc.has("edge_clear_m")):
			continue

		var build_id: String = "%s_%s_build" % [t["id"], w]
		var build: Dictionary = {}

		for job in t.get("jobs", []):
			if str(job.get("id", "")) == build_id:
				build = job

		var ids: Array = []

		if t[w].has("id"):
			ids.append(int(t[w]["id"]))

		for s in t[w].get("sites", []):
			ids.append(int(s[0]))

		if not build.is_empty():
			ids.append(int(build.get("site", -1)))

			for s in build.get("sites", []):
				ids.append(int(s[0]))

		ids = ids.filter(func(id): return int(id) >= 0)
		var once: Array = []

		for id in ids:
			if not once.has(id):
				once.append(id)

		ids = once
		var said: String = str(wc.get("name", w))

		if int(build.get("built_n", 0)) > 0 or not ids.all(func(id): return town.items == null or town.items.crew_site_remove(int(id), str(t["id"]), true)):
			town._log(t, "Pax: %s stands over a road, but its build has started; it stays" % said)
			continue

		for id in ids:
			if town.items != null:
				town.items.crew_site_remove(int(id), str(t["id"]))

		var lots: String = "%s_%s_lot" % [t["id"], w]
		t["jobs"] = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("id", "")) != build_id and not str(j.get("id", "")).begins_with(lots))
		var state: String = str(t[w].get("state", ""))
		t[w] = {"state": "site", "try": int(t[w].get("try", 0)) + 1 if state == "site" else 0}
		town.growth.free_lot(t, w)

		for k in town._spots.keys().filter(func(k): return str(k).begins_with("%s_%s_" % [t["id"], w])):
			town._spots.erase(k)

		town._log(t, "Pax takes up %s's plan (%d sites): its lot reached a road; he plans it again" % [said, ids.size()])


static func _repair_hall(town, t: Dictionary) -> void:
	if t.get("hall") == null or not t.has("centre") or not (t["centre"] as Dictionary).has("hall_site"):
		return

	var site: Vector2 = Vector2(float(t["centre"]["hall_site"][0]), float(t["centre"]["hall_site"][1]))

	if site.distance_to(Vector2(float(t["hall"]["x"]), float(t["hall"]["z"]))) < 1.0:
		return

	t["hall"] = {"x": site.x, "z": site.y}

	if town.npcs != null:
		for id in t.get("staff", []):
			if town.npcs.npcs.has(str(id)):
				town.npcs.npcs[str(id)]["home"] = town.stand_spot(town.staff[str(id)])

	town._log(t, "Pax moved the town hall spot to his hall site at %d, %d" % [int(site.x), int(site.y)])


# Where a main road leaves the centre (Lane A c0599170: Mountain Rd's first piece ran 4.8 m from the hall site; Dave 27 Dec 2026: Pax plans
# buildings off the roads, and he chooses the town hall spot). The hall site is kept clear by roads.hall_clear_m (its box middle to a road
# line; the 25 m hall and part of its pad): the start moves round the centre's edge (up to 90 degrees each way), and if no start clears it, the
# road goes from a (turned) start first to a point beside the hall and on from there. [begin], [start] or [start, beside]; [begin] unchanged
# when the hall is not in the way or no choice clears it (logged).
static func road_start(town, t: Dictionary, from: Vector2, half: float, begin: Vector2, to: Vector2) -> Array:
	if not t.has("centre") or not (t["centre"] as Dictionary).has("hall_site"):
		return [begin]

	var hall: Vector2 = Vector2(float(t["centre"]["hall_site"][0]), float(t["centre"]["hall_site"][1]))
	var r: float = float(town.cfg.get("roads", {}).get("hall_clear_m", 20.0))
	var reach: float = float(town.cfg.get("roads", {}).get("hall_look_m", 120.0))

	if _clear_of(hall, r, [begin, begin + (to - begin).normalized() * reach]):
		return [begin]

	var out: Vector2 = (begin - from).normalized()

	for pass_k in 2:   # first a turned start alone; then a turned start with a point beside the hall (Lane A 2ac87e11: the hall stands on the road's way)
		for step in range(0, 7):   # 15 degrees a step, up to 90 each way
			for sgn in ([1.0] if step == 0 else [1.0, -1.0]):
				var b: Vector2 = from + out.rotated(sgn * deg_to_rad(15.0 * step)) * half
				var dir: Vector2 = (to - b).normalized()

				if pass_k == 0:
					if step > 0 and _clear_of(hall, r, [b, b + dir * reach]):
						town._log(t, "Pax: the road leaves the centre at %d, %d, clear of the hall site" % [int(b.x), int(b.y)])
						return [b]

					continue

				for side in [1.0, -1.0]:
					for ahead in [0.0, r * 0.5, r]:
						for wide in [r + 2.0, r + 6.0]:
							var beside: Vector2 = hall + dir * ahead + dir.orthogonal() * side * wide

							if _clear_of(hall, r * 0.9, [b, beside, beside + (to - beside).normalized() * reach]):
								town._log(t, "Pax: the road leaves the centre at %d, %d and goes round the hall site by %d, %d" % [int(b.x), int(b.y), int(beside.x), int(beside.y)])
								return [b, beside]

	town._log(t, "Pax: no road start clear of the hall site; the road passes it")
	return [begin]


# True when no piece of the polyline `pts` comes within r of `p`.
static func _clear_of(p: Vector2, r: float, pts: Array) -> bool:
	for k in pts.size() - 1:
		if Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1]).distance_to(p) < r:
			return false

	return true


# Once the main roads are planned (plan_next_road), Pax keeps the hall site clear of them (Lane A c0599170, 2ac87e11: the site lay on Mountain
# Rd's way, 4.8 m off; Dave 27 Dec 2026: "Pax should choose the town hall location"): a site within roads.hall_clear_m of a road piece moves
# round the founding stone at the same distance, 15 degrees a step, to the nearest spot that clear of every road piece. Not once the hall's
# blueprint is laid. The ring paths round the centre do not count (they stand at its edge).
static func hall_clear(town, t: Dictionary) -> void:
	if not t.has("centre") or not (t["centre"] as Dictionary).has("hall_site") or str((t.get("town_hall", {}) if t.get("town_hall") is Dictionary else {}).get("state", "site")) != "site":
		return

	if (t.get("jobs", []) as Array).any(func(j): return str(j.get("id", "")).begins_with("%s_town_hall_lot" % t["id"])):
		return   # the hall's lot is laid out: the site stays (recheck #3121)

	var r: float = float(town.cfg.get("roads", {}).get("hall_clear_m", 20.0))
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var site: Vector2 = Vector2(float(t["centre"]["hall_site"][0]), float(t["centre"]["hall_site"][1]))

	if _off_roads(t, site, r):
		return

	var far: float = site.distance_to(stone)
	var base: float = (site - stone).angle()

	for step in range(1, 13):
		for sgn in [1.0, -1.0]:
			var at: Vector2 = stone + Vector2.from_angle(base + sgn * deg_to_rad(15.0 * step)) * far

			if _off_roads(t, at, r) and not _in_lots(town, t, at, r):
				t["centre"]["hall_site"] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1)]
				_repair_hall(town, t)   # t.hall and the staff's homes follow the site (logged)
				return

	town._log(t, "Pax: no hall site %d m clear of the roads; the hall stays at %d, %d" % [int(r), int(site.x), int(site.y)])


static func _off_roads(t: Dictionary, p: Vector2, r: float) -> bool:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "road" and job.has("a") and job.has("b"):
			if Geometry2D.get_closest_point_to_segment(p, Vector2(float(job["a"][0]), float(job["a"][1])), Vector2(float(job["b"][0]), float(job["b"][1]))).distance_to(p) < r:
				return false

	return true


# True when p lies within r of the yard or of another building's lot (a moved hall site is kept off them; recheck #3121).
static func _in_lots(town, t: Dictionary, p: Vector2, r: float) -> bool:
	var boxes: Array = []

	if t.get("yard") is Dictionary and (t["yard"] as Dictionary).has("half_l"):
		boxes.append(t["yard"])

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "lot" and job.has("rect"):
			boxes.append(job["rect"])

	for b in boxes:
		if town._lot_box(b).grow(r).has_point(p):
			return true

	return false


# The lot job for building w at spot k (ServerTown._level_lot): tree rows 2 m apart over the box, then yard_patch_m patches: the box at its
# mean ground, then the buffer (level_patches, the one levelling rule). when: the log's words for when it is levelled ("first", or "round it
# once it stands" for an early works' pad, never refused). A refused first spot ("steep" or "kept") sends Pax to spot k + 1. A spot refused as
# "steep" in an earlier round of tries is levelled as far as it goes the next time (the town is never stuck: every spot had its chance); a
# "kept" one (a road or a player's piece under the box) never.
static func level_lot(town, t: Dictionary, w: String, k: int, rect: Dictionary, what: String, when: String) -> void:
	var made: Array = level_patches(town, t, w, rect)
	var steep: Dictionary = t.get("lot_steep", {})   # w -> the spots refused as too steep (kept through Pax's retry rounds)
	var seen: bool = str(made[3]) == "steep" and ((steep.get(w, []) as Array).has(float(k)) or w in FIXED_LOTS)   # floats: a saved town's JSON reads them back so; a fixed place (the hall) is never refused as steep (Lane B 43750273: a town on a hill got no hall)

	var fixed: bool = str(made[3]) == "kept" and w in FIXED_LOTS and when == "first" and t.get(w) is Dictionary

	if fixed:   # the hall, pavilion or job board has a fixed place: the nearest free place that passes, else best effort (coordinator 2 Jan 2027)
		var d: Variant = _find_shift(town, t, w, rect)

		if d is Vector2:
			var sh: Dictionary = t.get("lot_shift", {})
			var mine: Dictionary = sh.get(w, {})
			mine[str(k)] = [snappedf(spot_shift(t, w, k).x + (d as Vector2).x, 0.01), snappedf(spot_shift(t, w, k).y + (d as Vector2).y, 0.01)]
			sh[w] = mine
			t["lot_shift"] = sh
			var cache: Variant = town.get("_spots")

			if cache is Dictionary:
				for key in (cache as Dictionary).keys().filter(func(key): return str(key).begins_with("%s_%s_" % [t["id"], w])):
					(cache as Dictionary).erase(key)   # ServerTown._plan_spot looks again, with the shift

			town._dirty = true
			town._log(t, "Pax: a road or building is under %s's spot; he moves it %d m" % [what, roundi((d as Vector2).length())])
			return

		town._log(t, "Pax: no free place near %s's spot; its ground is levelled as far as it goes" % what)   # never refused without an end

	if seen:
		town._log(t, "Pax: no flatter spot for %s; its ground is blended in as far as it goes" % what)   # never stuck: the last spot is levelled, best effort
	elif not fixed and not bool(made[2]) and when == "first" and t.get(w) is Dictionary:   # the one levelling rule refuses the spot: Pax tries the next one
		t[w]["try"] = k + 1

		if str(made[3]) == "steep":
			steep[w] = (steep.get(w, []) as Array) + [float(k)]
			t["lot_steep"] = steep

		var growth = town.get("growth")

		if growth != null:
			growth.free_lot(t, w)   # a house's street lot is free again

		town._dirty = true
		town._log(t, "Pax: the ground round %s's spot is %s; he tries the next spot" % [what, "too steep to blend in 8 m" if str(made[3]) == "steep" else "not free under it"])
		return

	steep.erase(w)
	var clear: Dictionary = clear_rect(town, w, rect)
	t["jobs"].append({"id": "%s_%s_lot%d" % [t["id"], w, k], "kind": "lot", "name": "%s's lot" % what, "rect": rect, "clear": clear, "rows": int(ceil(float(clear["half_w"]))) + 1, "row": 0,
		"patches": made[0], "i": 0, "y": float(made[1]), "tries": 0, "prio": int(town.cfg.get("works", {}).get(w, {}).get("prio", 430)) - 5, "after": []})
	town._order_ready(t["jobs"].back())
	town._dirty = true
	town._log(t, "Pax: %s's lot to be cleared and levelled %s" % [what, when])


const FIXED_LOTS := ["town_hall", "pavilion", "job_board"]   # their places are fixed (ServerTown._plan_spot): one to three spots, no road-clear test


# The shift of building w's spot k (ServerTown._plan_spot adds it to the spot's middle): Vector2.ZERO when none.
static func spot_shift(t: Dictionary, w: String, k: int) -> Vector2:
	var s: Variant = (t.get("lot_shift", {}) as Dictionary).get(w, {}).get(str(k), [])
	return Vector2(float(s[0]), float(s[1])) if s is Array and (s as Array).size() == 2 else Vector2.ZERO


# The nearest shift of rect (rings lots.shift_step_m apart, out to lots.shift_max_m) whose box is free (no road, water, other lot or piece
# within lots.min_w of it) and that the one levelling rule takes; null when none. At most lots.shift_full full plans are worked out.
static func _find_shift(town, t: Dictionary, w: String, rect: Dictionary) -> Variant:
	var lc: Dictionary = _lc(town)
	var step: float = float(lc.get("shift_step_m", 3.0))
	var far: float = float(lc.get("shift_max_m", 24.0))
	var gap_m: float = maxf(float(town.cfg.get("lot_gap_m", 1.0)), float(lc.get("min_w", 3.0)))   # room for the narrowest buffer (#3277 review: nearer, the buffer's road side is a step)
	var centre: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var keep: Callable = keep_fn(town, t, {"id": "%s_%s_lot" % [t["id"], w], "rect": rect}, centre, far + float(rect["half_l"]) + float(rect["half_w"]) + 10.0, true)
	var free: bool = bool(town.cfg.get("works", {}).get(w, {}).get("lot_free", false))
	var fulls: int = 0
	var r: float = step

	while r <= far + 0.001:
		var n: int = maxi(8, ceili(TAU * r / step))

		for i in n:
			var d: Vector2 = Vector2.from_angle(TAU * float(i) / float(n)) * r
			var moved: Dictionary = rect.merged({"x": centre.x + d.x, "z": centre.y + d.y}, true)

			if _box_near(moved, keep, gap_m) or (not free and town.has_method("_lot_taken") and town._lot_taken(t, w, moved)):
				continue   # _lot_taken: as ServerTown._plan_spot (pits, street house lots, other lots)

			if bool(level_patches(town, t, w, moved)[2]):
				return d

			fulls += 1

			if fulls >= int(lc.get("shift_full", 8)):
				return null

		r += step

	return null


# Whether any point of the box (a 2 m grid and its edges) is within gap_m of a kept thing.
static func _box_near(rect: Dictionary, keep: Callable, gap_m: float) -> bool:
	var hl: float = float(rect["half_l"])
	var hw: float = float(rect["half_w"])
	var dir: Vector2 = Vector2.from_angle(float(rect["dir"]))
	var us: Array = range(0, ceili(2.0 * hl / 2.0) + 1).map(func(i): return minf(-hl + 2.0 * float(i), hl))
	var vs: Array = range(0, ceili(2.0 * hw / 2.0) + 1).map(func(j): return minf(-hw + 2.0 * float(j), hw))

	for u in us:
		for v in vs:
			if float(keep.call(Vector2(float(rect["x"]), float(rect["z"])) + dir * float(u) + dir.orthogonal() * float(v))) <= gap_m:
				return true

	return false


# True when p is within r of the centreline of any road or path order of the town, open or done (moved from ServerTown._near_road, which
# still calls it).
static func near_road(t: Dictionary, p: Vector2, r: float) -> bool:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and job.has("a"):
			var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
			var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))

			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < r:
				return true

	return false


# --- Levelling never touches a road (L1; Dave 1 Jan 2027, live 16815: "npcs seem to be doing weird stuff to the terrain even on the roads.
# this was a smooth path earlier and now its got lumps and bumps", and a lot's pad that "made some strange lump level out into the road").
# Cause: a pad or feather patch was left out only when its centre was within lots.road_clear_m (3 m) of a road's line, but its 5 x 5 spots
# cut and fill with 2.5 m spheres, 4.5 m round that centre: across the road. Each patch was also flattened to one height, so the feather
# was a row of flat pads with steps between them. Now, when the crew comes to a patch (spot_plan):
# - no spot of a lot is edited whose sphere would reach a road or path surface (any order, open or done; road_gap);
# - a pad or feather spot gets its own height (ring_want) and a 1.2 m sphere (as a player foundation's blend), so the ring is smooth;
# - the buffer eases back to the ground toward a road over its own width (L2, LevelPlan), so it never ends in a step at the road's edge;
# - a spot in another building's lot is left.
# The yard and the drop-off loop keep their flat patches (their own ground plan, laid before or with their roads).
const RING_SPHERE_M := 1.2   # ServerItems.GARDEN_FEATHER_SPHERE_M: the blend's cut and fill spheres
const BOX_SPHERE_M := 2.5    # ServerItems.LEVEL_SPHERE_M: a flat patch's spheres


# The road and path surfaces of the town: [a, b, half] rows (half: the widest lane plus lots.road_surface_m for the road's own 1 m half
# width and 0.9 m smoothing sphere). Read once a patch (spot_plan), not once a spot.
static func road_rows(town, t: Dictionary) -> Array:
	var surface: float = float(town.cfg.get("lots", {}).get("road_surface_m", 1.9))
	var rows: Array = []

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and job.has("a") and job.has("b"):
			var lane: float = 0.0

			for l in job.get("lanes", [0.0]):
				lane = maxf(lane, absf(float(l)))

			rows.append([Vector2(float(job["a"][0]), float(job["a"][1])), Vector2(float(job["b"][0]), float(job["b"][1])), lane + surface])

	return rows


# How far p lies outside the nearest road or path surface; INF with no road. rows: road_rows (read here when not given).
static func road_gap(town, t: Dictionary, p: Vector2, rows: Variant = null) -> float:
	var best: float = INF

	for r in (rows if rows is Array else road_rows(town, t)):
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) - float(r[2]))

	return best


# A buffer spot's height by the one levelling rule (LevelPlan.want), clamped to lots' max cut; NAN: leave it (past the buffer, near a road,
# another lot, a piece or a trunk, or already within LevelPlan.SLACK_M). keep: keep_fn (read here when not given). A saved lot's old ring out to
# lots.old_ring_m (repair 6, flag 3) goes back to the generated ground past the new buffer.
static func ring_want(town, t: Dictionary, job: Dictionary, at: Vector2, g: float, keep: Variant = null, old: bool = false) -> float:
	var r: Dictionary = job["rect"]

	if LevelPlan.gap(r, at) <= 0.0 or ((t.get("yard", {}) as Dictionary).has("half_l") and LevelPlan.gap(t["yard"], at) <= 0.0):
		return NAN   # the box is its own patches' (and an early works' pad never digs under the building)

	var k: Callable = keep if keep is Callable else keep_fn(town, t, job, at, 12.0)

	if old and town.items != null and town.items.has_method("_ground_top"):   # repair 6 mends only what the old pad made (#3277 review)
		var now: float = float(town.items._ground_top(at.x, at.y))

		if is_nan(now) or absf(now - float(job.get("y", g))) > float(_lc(town).get("old_pad_m", 0.3)):
			return NAN   # changed since (a later lot's buffer, a pit, a player's dig) or never on the flat pad: left

	var w: Array = LevelPlan.want(r, float(job.get("y", g)), at, g, _ground_fn(town), k, _lc(town))

	if w.is_empty() and old and LevelPlan.gap(r, at) > 0.0 and LevelPlan.gap(r, at) < float(_lc(town).get("old_ring_m", 18.0)) and float(k.call(at)) >= RING_SPHERE_M + float(_lc(town).get("keep_gap", 0.5)):
		return g   # the old flat pad's ground goes back to the land (ServerItems skips a spot already there)

	return float(w[0]) if not w.is_empty() else NAN


# The spots of patch p the crew edits now, with their heights and sphere sizes: [spots, targets, radii] for ServerItems.crew_level
# (empty targets and radii: every spot at the patch's one height with the usual sphere).
# - A lot's pad or feather patch: each spot its own height (ring_want), 1.2 m spheres.
# - A lot's box patch and the drop-off loop (laid after the road it sits beside): the patch's one height, but a spot whose 2.5 m sphere
#   would reach a road surface takes a 1.2 m sphere, and one whose 1.2 m sphere would reach it is left.
# - Other kinds (the yard): unchanged.
static func spot_plan(town, t: Dictionary, job: Dictionary, p: Array, spots: Array) -> Array:
	var kind: String = str(job.get("kind", ""))

	if not (kind == "lot" and job.has("rect")) and kind != "drop":
		return [spots, [], []]

	var road_keep: float = float(town.cfg.get("lots", {}).get("road_keep_m", 0.5))
	var at0: Vector2 = Vector2(float(p[0]), float(p[1]))
	var rows: Array = road_rows(town, t).filter(func(r): return Geometry2D.get_closest_point_to_segment(at0, r[0], r[1]).distance_to(at0) < float(r[2]) + 12.0)   # only the roads near this patch
	var kept: Array = []
	var targets: Array = []
	var radii: Array = []
	var cut: float = float(town.cfg.get("yard", {}).get("max_cut_m", 1.5))
	var flat: bool = kind == "drop" or p.size() <= 2

	if flat:
		var y: float = float(job.get("patch_y", job.get("y", 0.0)))
		var small: bool = false

		var box_keep: Callable = keep_fn(town, t, job, at0, 6.0) if kind == "lot" else Callable()   # trunks past the box edge, other lots and placed pieces (r49)

		for off in spots:
			var gap: float = float(box_keep.call(at0 + (off as Vector2))) if box_keep.is_valid() else road_gap(town, t, at0 + (off as Vector2), rows)

			if gap < RING_SPHERE_M + road_keep:
				continue

			small = small or gap < BOX_SPHERE_M + road_keep
			kept.append(off)
			targets.append(y)
			radii.append(BOX_SPHERE_M if gap >= BOX_SPHERE_M + road_keep else RING_SPHERE_M)

		return [kept, targets, radii] if small else [kept, [], []]

	var keep: Callable = keep_fn(town, t, job, at0, 12.0)   # the roads, lots, pieces and trunks near this patch, read once
	var old: bool = p.size() > 3 and int(p[3]) == 3

	for off in spots:
		var at: Vector2 = at0 + (off as Vector2)
		var g: float = _ground(town, at)
		var want: float = ring_want(town, t, job, at, g, keep, old)

		if is_nan(want):
			continue

		kept.append(off)
		targets.append(clampf(want, g - cut, g + cut))   # never more than max_cut_m from the ground (Dave 21 Dec 2026: "a giant hole")
		radii.append(RING_SPHERE_M)

	return [kept, targets, radii]

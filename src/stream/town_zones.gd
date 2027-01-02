extends RefCounted

# The town's zone map (design/TOWN_ROOT_CAUSES_PLAN.md R3 and R7, slice 1; Dave 30 Dec 2026, go 21:44Z). Pax keeps one plan per town; every
# siting reads it, and nothing seeks its own spot outside it. Slice 1 records the zones; later slices put the works, the store piles, the
# drop-off and the logs in them.
#
# t["zones"] = {
#   "store":   {"x", "z", "dir", "half_m"}            the store square on the centre: store piles in rows (R3)
#   "works":   [[x, z], ...]                           the works ring just inside the circle road: smithy, smelter, kiln first (R4)
#   "dropoff": {"x", "z", "dir", "half_m"}            Dave's 5 x 5 m square, one side on the circle road, by the store (R6)
#   "log_lot": {"x", "z", "dir", "half_l", "half_w"}  one open lot beside Mountain Rd near the town (R3); not levelled
#   "log_lot_try": day                                 no fit yet: Pax looks again after zones.log_lot.retry_days
# }
#
# Static funcs on the town (server_town.gd calls catch_up once a town tick, to keep its line count under tools/check_job_sets.py MAX_LINES).


static func _zc(town) -> Dictionary:
	return town.cfg.get("zones", {})


# Once a town tick: the centre zones as soon as the centre is set (old saves too), then the log lot once Mountain Rd is planned.
# Once a town tick (ServerTown): the store place for ServerItems (ownership by place, R5), the zone map, then Tom's job titles (slice 3).
static func tick(town, t: Dictionary) -> void:
	if town.items != null and "town_store_at" in town.items and not town.items.town_store_at.is_valid():
		town.items.town_store_at = func(id: String, pos: Vector3) -> bool: return store_at(id, pos, town)

	catch_up(town, t)
	preload("res://src/stream/town_centre_logs.gd").tick(town, t)   # the centre's logs piled, then moved to the yard (R-NPC-TOWN-CENTRE-LOGS)
	preload("res://src/stream/town_titles.gd").tick(town, t)


static func catch_up(town, t: Dictionary) -> void:
	if not bool(_zc(town).get("on", false)) or not t.has("centre"):
		return

	if not t.has("zones"):
		plan_centre(town, t)

	var z: Dictionary = t["zones"]
	var y: Dictionary = t.get("yard", {})

	if not y.is_empty() and z.has("store") and not y.has("store") and (y.get("goods", []) as Array).is_empty():
		y["store"] = _rect(z["store"])   # the yard's goods piles go to the store square (R3); a yard that has goods piles keeps them where they are
		town._log(t, "Pax: the town's goods go to the store square on the centre")

	if not y.is_empty() and z.has("log_lot") and not y.has("log_lot") and (y.get("pile_order", []) as Array).is_empty():
		y["log_lot"] = (z["log_lot"] as Dictionary).duplicate()   # the yard's log piles go to the log lot (R3)
		town._log(t, "Pax: the town's logs go to the log lot beside Mountain Rd")

	mark_dropoff(town, t)

	if not z.has("log_lot") and t.has("roads") and not t.has("roads_todo") and town._day(town._now()) >= int(z.get("log_lot_try", -1)):
		plan_log_lot(town, t)


# The store square, the works ring and the drop-off, from the centre: its founding stone, half size and mountain heading.
# The hall stands outside on the mountain side and the well 8 m off the stone away from it, so the store takes one side of the square
# and the works the other.
static func plan_centre(town, t: Dictionary) -> void:
	var zc: Dictionary = _zc(town)
	var c: Dictionary = t["centre"]
	var stone: Vector2 = Vector2(float(c["stone"][0]), float(c["stone"][1]))
	var half: float = float(c["half_m"]) * (2.0 / 3.0 if str(c.get("layout", "")) == "courtyard" else 1.0)   # the store and works lie across the centre: a courtyard is 2/3 as wide (ServerTown._centre_ring)
	var dir: Vector2 = Vector2.from_angle(float(c.get("dir", 0.0)))
	var side: Vector2 = dir.orthogonal()
	var store_mid: Vector2 = stone + side * half * float(zc.get("store_out_share", 0.45))
	var drop_half: float = float(zc.get("dropoff_half_m", 2.5))
	var drop_at: Vector2 = stone + side * (half - drop_half - float(zc.get("dropoff_in_m", 1.0)))   # its outer side just inside the circle road's near lane
	var works: Array = []
	var r: float = maxf(half - float(zc.get("works_in_m", 8.0)), 0.0)
	var step: float = deg_to_rad(float(zc.get("works_step_deg", 30.0)))

	for k in int(zc.get("works_spots", 5)):
		var turn: float = step * floorf((k + 1) / 2.0) * (1.0 if k % 2 == 1 else -1.0)   # 0, +1, -1, +2, -2 steps round the far side
		var at: Vector2 = stone + (-side).rotated(turn) * r
		works.append([snappedf(at.x, 0.1), snappedf(at.y, 0.1)])

	t["zones"] = {"store": {"x": snappedf(store_mid.x, 0.1), "z": snappedf(store_mid.y, 0.1), "dir": side.angle(), "half_m": snappedf(half * float(zc.get("store_half_share", 0.25)), 0.1)},
		"works": works, "dropoff": {"x": snappedf(drop_at.x, 0.1), "z": snappedf(drop_at.y, 0.1), "dir": side.angle(), "half_m": drop_half}}
	town._log(t, "Pax: zone map: store square at %d, %d; %d works spots; drop-off at %d, %d" % [int(store_mid.x), int(store_mid.y), works.size(), int(drop_at.x), int(drop_at.y)])


# The log lot (Dave 30 Dec 2026: "an open lot along the mountain rd close to town ... it does not need to be leveled"): along Mountain Rd
# from the centre's edge out to max_m from the founding stone, every step_m, either side, the first spot where the lot stands clear of every
# road (road_clear_m), out of the water, off the centre, and rises at most max_rise_m across it. Trees and stumps in it are the loggers'
# to clear (slice 3). None: Pax looks again after retry_days.
static func plan_log_lot(town, t: Dictionary) -> bool:
	var lc: Dictionary = _zc(town).get("log_lot", {})
	var z: Dictionary = t["zones"]
	var road: Dictionary = {}

	for r in t.get("roads", []):
		if str(r.get("to", "")) == "mountain":
			road = r
			break

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var half: float = float(t["centre"]["half_m"])
	var hl: float = float(lc.get("half_l", 15.0))
	var hw: float = float(lc.get("half_w", 10.0))
	var clear: float = float(lc.get("road_clear_m", 4.0))
	var max_m: float = float(lc.get("max_m", 120.0))
	var step: float = float(lc.get("step_m", 5.0))
	var pts: Array = (road.get("points", []) as Array).map(func(p): return Vector2(float(p[0]), float(p[1])))

	for n in range(1, pts.size()):
		var a: Vector2 = pts[n - 1]
		var b: Vector2 = pts[n]
		var along: Vector2 = (b - a).normalized() if a.distance_to(b) > 0.01 else Vector2.RIGHT
		var u: float = 0.0

		while u <= a.distance_to(b):
			var p: Vector2 = a + along * u
			u += step

			if p.distance_to(stone) > max_m:
				return _none(town, t, z, lc)

			for s in [1.0, -1.0]:
				var at: Vector2 = p + along.orthogonal() * s * (clear + hw + 0.5)   # 0.5 m spare: its own road's line is not on the clear line

				if at.distance_to(stone) - Vector2(hl, hw).length() < half + clear:
					continue   # on the centre

				if _lot_ok(town, t, at, along, hl, hw, clear, float(lc.get("max_rise_m", 4.0))):
					z["log_lot"] = {"x": snappedf(at.x, 0.1), "z": snappedf(at.y, 0.1), "dir": along.angle(), "half_l": hl, "half_w": hw}
					z.erase("log_lot_try")
					town._log(t, "Pax: the log lot beside Mountain Rd at %d, %d (%d x %d m)" % [int(at.x), int(at.y), int(hl * 2.0), int(hw * 2.0)])
					return true

	return _none(town, t, z, lc)


static func _none(town, t: Dictionary, z: Dictionary, lc: Dictionary) -> bool:
	if not z.has("log_lot_try"):
		town._log(t, "Pax: no open ground for the log lot beside Mountain Rd yet; I will look again")

	z["log_lot_try"] = town._day(town._now()) + int(lc.get("retry_days", 1))
	return false


# The lot's corners, edge middles and middle: dry, no road or road point within road_clear_m of the box, a height range of max_rise_m or less.
static func _lot_ok(town, t: Dictionary, at: Vector2, along: Vector2, hl: float, hw: float, clear: float, max_rise: float) -> bool:
	var side: Vector2 = along.orthogonal()
	var lo: float = INF
	var hi: float = -INF
	var kind_at: Callable = town.items.water_kind_at if town.items != null and "water_kind_at" in town.items else Callable()

	for i in [-1.0, 0.0, 1.0]:
		for j in [-1.0, 0.0, 1.0]:
			var q: Vector2 = at + along * hl * i + side * hw * j

			if kind_at.is_valid() and str((kind_at.call(q.x, q.y) as Dictionary).get("kind", "")) != "":
				return false

			if town.ground_height.is_valid():
				var y: float = float(town.ground_height.call(q.x, q.y))
				lo = minf(lo, y)
				hi = maxf(hi, y)

	if hi - lo > max_rise:
		return false

	var reach: float = Vector2(hl, hw).length() + clear

	for r in t.get("roads", []):
		var pts: Array = r.get("points", [])

		for n in pts.size():
			var a: Vector2 = Vector2(float(pts[n][0]), float(pts[n][1]))
			var b: Vector2 = Vector2(float(pts[mini(n + 1, pts.size() - 1)][0]), float(pts[mini(n + 1, pts.size() - 1)][1]))
			var seg: float = a.distance_to(b)
			var u: float = 0.0

			while u <= seg:   # along the road between its points, every 2 m
				var d: Vector2 = a.lerp(b, u / seg if seg > 0.01 else 0.0) - at
				u += 2.0

				if d.length() < reach and absf(d.dot(along)) < hl + clear and absf(d.dot(side)) < hw + clear:
					return false

	return true


# The drop-off's white chalk line on the ground (Dave 30 Dec 2026: "about 5m by 5m with a white chalk like line around it"), laid once:
# structures.json "town_dropoff", its world id kept in zones.dropoff.mark. It waits while the item row or the ground is not there yet.
# Godot's yaw turns local x to (cos a, -sin a) on x/z, so the square's sides follow dir at yaw -dir.
static func mark_dropoff(town, t: Dictionary) -> void:
	var d: Dictionary = t.get("zones", {}).get("dropoff", {})

	if d.is_empty() or d.has("mark") or not ("items" in town) or town.items == null or not town.items.has_method("crew_place_mark") or town.items.table.number_of("town_dropoff") <= 0:
		return

	var id: int = town.items.crew_place_mark("town_dropoff", Vector3(float(d["x"]), 0.0, float(d["z"])), -rad_to_deg(float(d["dir"])), str(t["id"]))

	if id >= 0:
		d["mark"] = id
		town._log(t, "Pax: chalk line round the drop-off square by the store")


# Whether a ground point lies in the drop-off square (slice 5 reads it for the deposit page).
static func in_dropoff(t: Dictionary, x: float, z: float) -> bool:
	var d: Dictionary = t.get("zones", {}).get("dropoff", {})

	if d.is_empty():
		return false

	var rel: Vector2 = (Vector2(x, z) - Vector2(float(d["x"]), float(d["z"]))).rotated(-float(d["dir"]))
	return absf(rel.x) <= float(d["half_m"]) and absf(rel.y) <= float(d["half_m"])


# A works on the centre's works ring (zones.ring_works; R4, Dave 30 Dec 2026: "the smelter and the smithy should have been build in the town
# center in the beginning with a kiln also"): its k-th try is the ring's k-th free spot, its front toward the founding stone.
# {} when the works is not a ring works, the zones are not set, or every spot was tried.
static func works_at(town, t: Dictionary, w: String, k: int) -> Dictionary:
	if not (_zc(town).get("ring_works", []) as Array).has(w) or not t.has("zones"):
		return {}

	var spots: Array = t["zones"].get("works", [])
	var clear: float = float(_zc(town).get("works_road_clear_m", 6.0))
	var free: Array = spots.filter(func(s): return not near_road(t, Vector2(float(s[0]), float(s[1])), clear))   # off every road and path (Lane A e06d849a: the smithy stood on one)

	if k >= free.size():
		return {}

	var at: Vector2 = Vector2(float(free[k][0]), float(free[k][1]))
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	return {"at": at, "dir": (stone - at).normalized() if stone.distance_to(at) > 0.1 else Vector2.RIGHT}


# Whether a point lies within m of a road's line (t.roads) or of a road or path order's piece (a to b: the centre paths, the yard road).
static func near_road(t: Dictionary, at: Vector2, m: float) -> bool:
	for r in t.get("roads", []):
		var pts: Array = r.get("points", [])

		for n in range(pts.size() - 1):
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at, Vector2(float(pts[n][0]), float(pts[n][1])), Vector2(float(pts[n + 1][0]), float(pts[n + 1][1])))) < m:
				return true

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and job.has("a") and job.has("b") and not bool(job.get("rocks_only", false)):
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at, Vector2(float(job["a"][0]), float(job["a"][1])), Vector2(float(job["b"][0]), float(job["b"][1])))) < m:
				return true

	return false


# Whether a ring works can be laid now: the ring is planned (no yard needed).
static func ring_ok(town, t: Dictionary, w: String) -> bool:
	return (_zc(town).get("ring_works", []) as Array).has(w) and not t.get("zones", {}).get("works", []).is_empty()


# A zone rect for the pile slots: the store square as a rect {x, z, dir, half_l, half_w}.
static func _rect(sq: Dictionary) -> Dictionary:
	return {"x": float(sq["x"]), "z": float(sq["z"]), "dir": float(sq["dir"]), "half_l": float(sq["half_m"]), "half_w": float(sq["half_m"])}


# Pile slot k in a rect: rows across its width, one pile every step_m along its length from its near end, the next row row_m on; past the
# last row the slots start again half a step on (more kinds than room: piles stand closer, never outside).
static func slot(r: Dictionary, k: int, step_m: float, row_m: float) -> Vector2:
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var hl: float = float(r["half_l"])
	var hw: float = float(r["half_w"])
	var per_row: int = maxi(int(floor((2.0 * hl - 2.0) / step_m)), 1)
	var rows: int = maxi(int(floor((2.0 * hw - 2.0) / row_m)), 1)
	var kk: int = maxi(k, 0)
	var lap: int = floori(float(kk) / float(per_row * rows))
	var i: int = kk % (per_row * rows)
	var along: float = -hl + 1.0 + step_m * (0.5 + float(i % per_row)) + (step_m * 0.5 if lap % 2 == 1 else 0.0)
	var across: float = -hw + 1.0 + row_m * (0.5 + floorf(float(i) / float(per_row)))
	return Vector2(float(r["x"]), float(r["z"])) + dir * minf(along, hl - 1.0) + dir.orthogonal() * across


# Ownership by place (R5; Dave 30 Dec 2026: "no resource dropped on the ground belongs to town stores until it is gathered and returned to
# the storage area where guards can protect it"): whether a town's pile at `pos` lies in its store area: the centre circle (the store square
# and the works ring in it), the log lot, or the yard until it is retired. A town without a zone map keeps every pile locked, as before.
# ServerItems.town_store_at calls it (bound to the town): a town pile outside is a world good anyone may take.
static func store_at(town_id: String, pos: Vector3, town) -> bool:
	var t: Dictionary = town.town_of(town_id)

	if t.is_empty() or not t.has("zones") or not t.has("centre"):
		return true

	var p: Vector2 = Vector2(pos.x, pos.z)
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))

	if p.distance_to(stone) <= float(t["centre"]["half_m"]) + float(_zc(town).get("store_ring_m", 4.0)):
		return true

	for r in [t["zones"].get("log_lot", {}), t.get("yard", {})]:
		if not (r as Dictionary).is_empty() and _in_rect(r, p, 2.0):
			return true

	return false


static func _in_rect(r: Dictionary, p: Vector2, margin: float) -> bool:
	var rel: Vector2 = (p - Vector2(float(r["x"]), float(r["z"]))).rotated(-float(r["dir"]))
	return absf(rel.x) <= float(r["half_l"]) + margin and absf(rel.y) <= float(r["half_w"]) + margin

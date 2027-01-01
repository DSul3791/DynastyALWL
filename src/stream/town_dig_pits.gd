extends RefCounted
# Dig pits (Dave 22 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFp4xggDWz7E2Uxr1aEgsQvNG: "the miners can always start a simple open pit mine to gather
# clay, and rocks and dirt and worms. they can also establish a place to dig on the beach for sand. if needed."). Pax's pit seeking, moved
# out of server_town.gd (its line cap, R-NPC-JOB-SETS); the rules are in server_town.gd's "Dig pits" header. Static functions on ServerTown
# (`town`); ServerTown keeps thin _dig_open and _dig_pit_day wrappers for its callers. The miner's pit close is TownMiner._dig_pit_close.


# Whether the town has an open pit that digs `item` (dig_pits kind).
static func open(town, t: Dictionary, item: String) -> bool:
	if not (town.cfg.get("dig_pits", {}) as Dictionary).has(item):
		return false

	for job in t.get("jobs", []):
		if str(job.get("dig", "")) == item and str(job.get("state", "")) != "done":
			return true

	return false


static func pit_day(town, t: Dictionary) -> void:
	var dc: Dictionary = town.cfg.get("dig_pits", {})

	if dc.is_empty() or not t.has("yard") or town.items == null or not "ground_material" in town.items or not (town.items.ground_material as Callable).is_valid() or not (t.get("staff", []) as Array).any(func(id): return str(town.staff.get(str(id), {}).get("role", "")) == "miner"):
		return

	for kind in dc:
		if not dc[kind] is Dictionary or open(town, t, str(kind)) or town._yard_count(t, str(kind)) >= int(dc[kind].get("keep", 40)):
			continue

		var spot: Dictionary = dig_spot(town, t, str(kind))

		if spot.is_empty():
			if int(t.get("dig_none_day", -1)) != town._day(town._now()):
				town._log(t, "Pax: no dry %s ground for a pit near the town" % kind)
				t["dig_none_day"] = town._day(town._now())

			continue

		var pc: Dictionary = dc[kind]
		var f: Dictionary = {"metal": kind, "x": spot["x"], "z": spot["z"], "yaw": float(spot["yaw"]), "a": float(pc.get("half_l_m", 4.0)), "b": float(pc.get("half_w_m", 3.0)),
			"top": 0.0, "thick": float(pc.get("depth_m", 2.0))}
		town._plan_pit(t, f, str(kind))


# A spot for a `kind` pit: the first ring point (rings_m [from, to, step], angles a ring) round the yard (sand: round the sea place, then the
# yard) whose ground is one of the kind's grounds, dry for its water_clear_m, at least road_clear_m off a road, off the building lots and
# pit_gap_m from another pit. {"x", "z", "yaw"} (the pit's long way along the ring), or {}.
static func dig_spot(town, t: Dictionary, kind: String) -> Dictionary:
	var pc: Dictionary = (town.cfg.get("pit", {}) as Dictionary).merged(town.cfg.get("dig_pits", {}).get(kind, {}), true)
	var stuff: Callable = town.items.ground_material if town.items != null and "ground_material" in town.items and (town.items.ground_material as Callable).is_valid() else Callable()

	if not stuff.is_valid():
		return {}

	var ready: Callable = town.items.ground_ready if "ground_ready" in town.items and (town.items.ground_ready as Callable).is_valid() else Callable()

	if ready.is_valid():   # a tile not in memory is read in the background (a read on the main thread takes seconds): its points wait for another day
		var look: Callable = stuff
		stuff = func(x, z): return str(look.call(x, z)) if bool(ready.call(x, z)) else ""

	var tiers: Array = pc.get("grounds", [[kind]])   # the kind's own ground first (clay), then the soils that lie on it
	var rings: Array = pc.get("rings_m", [60.0, 600.0, 20.0])
	var froms: Array = [Vector2(float(t["yard"]["x"]), float(t["yard"]["z"]))]

	var places: Array = pc.get("from", []) if pc.get("from", []) is Array else [pc["from"]]

	for k in range(places.size() - 1, -1, -1):   # sand: the beach by the sea place, then the fresh water's banks, before any sandy ground by the yard
		if t.get("places", {}).has(str(places[k])):
			var at: Array = t["places"][str(places[k])]
			froms.push_front(Vector2(float(at[0]), float(at[1])))

	for from in froms:
		for tier in tiers:
			var spot: Dictionary = ring_spot_of(town, t, pc, tier, from, rings, stuff)

			if not spot.is_empty():
				return spot

	return {}


# The pit's top outline along its long way (u, the ramp end reaching out at u0) and across (w), as _plan_pit lays it: Vector3(u0, u1, w).
static func pit_extent(pc: Dictionary, half_l: float, half_w: float, depth: float) -> Vector3:
	var u0: float = -half_l - (depth / float(pc.get("ramp_slope", 0.33)) - depth / float(pc.get("wall_slope", 0.8)))
	return Vector3(u0, half_l, half_w)


static func ring_spot_of(town, t: Dictionary, pc: Dictionary, grounds: Array, from: Vector2, rings: Array, stuff: Callable) -> Dictionary:
	if grounds.is_empty():
		return {}

	var n: int = maxi(int(pc.get("angles", 12)), 1)
	var margin: float = float(pc.get("margin_m", 2.0))
	var ext: Vector3 = pit_extent(pc, float(pc.get("half_l_m", 4.0)) + margin, float(pc.get("half_w_m", 3.0)) + margin, minf(float(pc.get("depth_m", 2.0)), float(pc.get("max_depth_m", 12.0))))
	var clear: float = float(pc.get("water_clear_m", 8.0))
	var road: float = float(pc.get("road_clear_m", 8.0))
	var yard: Rect2 = town._lot_box(t["yard"]).grow(road)
	var r: float = float(rings[0])

	while r <= float(rings[1]):
		for i in n:
			var ang: float = TAU * float(i) / float(n)
			var p: Vector2 = from + Vector2.from_angle(ang) * r
			var yaw: float = ang + PI * 0.5

			if not grounds.has(str(stuff.call(p.x, p.y))) or (t.get("pits", []) as Array).any(func(q): return Vector2(float(q["c"][0]), float(q["c"][1])).distance_to(p) < float(pc.get("pit_gap_m", 30.0))):
				continue

			var mid: Vector2 = p + Vector2((ext.x + ext.y) * 0.5, 0.0).rotated(yaw)   # the whole outline with its ramp: the yard, lots, roads and water round it
			var rect: Dictionary = {"x": mid.x, "z": mid.y, "dir": yaw, "half_l": (ext.y - ext.x) * 0.5, "half_w": ext.z}

			var reach: float = maxf(-ext.x, ext.z) + 2.0   # the square box _plan_pit keeps for the pit (no lot meets it later, _lot_taken)
			var square: Dictionary = {"x": p.x, "z": p.y, "dir": 0.0, "half_l": reach, "half_w": reach}

			if town._lot_box(rect).intersects(yard) or town._lot_taken(t, "dig", square):
				continue

			var ok: bool = true

			for q in [Vector2(ext.x, -ext.z), Vector2(ext.x, ext.z), Vector2(ext.y, -ext.z), Vector2(ext.y, ext.z), Vector2.ZERO]:   # the corners _plan_pit checks
				var c: Vector2 = p + q.rotated(yaw)

				if not town._dry_round(c, clear) or town._near_road(t, c, road):
					ok = false
					break

			if ok:
				return {"x": p.x, "z": p.y, "yaw": yaw}

		r += maxf(float(rings[2]), 1.0)

	return {}

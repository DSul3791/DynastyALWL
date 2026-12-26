extends RefCounted
# Route helpers for ServerTown._route (Dave 26 Dec 2026: "remember roads can go over water if we can build a bridge over it"): a way round
# the water against a bridge. Static funcs; `town` is the ServerTown.

static var _memo: Dictionary = {}   # water read at a quarter metre -> wet, kept for one _route call (begin to end); a road plan looks at the same
static var _on: bool = false        # points many times (A* clearances, bank walks, crossings)
static var reads: int = 0           # raw water reads and their time since the last begin (the probe prints them)
static var read_us: int = 0


static func begin() -> void:
	_memo = {}
	_on = true
	reads = 0
	read_us = 0


static func end() -> void:
	_memo = {}
	_on = false


# ServerTown._wet: water deeper than 5 cm at p; inside a _route call the read is kept by its quarter metre.
static func wet(town, p: Vector2) -> bool:
	if not town.water_depth.is_valid():
		return false

	var key: Vector2i = Vector2i(roundi(p.x * 4.0), roundi(p.y * 4.0))

	if _on and _memo.has(key):
		return _memo[key]

	var t0: int = Time.get_ticks_usec()
	var w: bool = float(town.water_depth.call(town._v3(p))) > 0.05
	reads += 1
	read_us += Time.get_ticks_usec() - t0

	if _on:
		_memo[key] = w

	return w


# The length of a way from `at` along `pts`.
static func _way_len(at: Vector2, pts: Array) -> float:
	var total: float = 0.0
	var prev: Vector2 = at

	for p in pts:
		total += prev.distance_to(p)
		prev = p

	return total


# The shortest 8-way grid length from `at` to `b` (ServerTown._detour walks world-axis cells and diagonals): the base a way round is held to,
# so a long road at a slant does not count the grid's own extra length (up to 8 percent) as a way round (review of #3102).
static func _grid_len(at: Vector2, b: Vector2) -> float:
	var d: Vector2 = (b - at).abs()
	return maxf(d.x, d.y) + (sqrt(2.0) - 1.0) * minf(d.x, d.y)


# True when crossing `c` takes the road past the first water on the straight way from `at` to `b` (review of #3102: a bridge over a side
# stream must not replace a dry way round and leave the road stranded). No water on the straight way: true.
static func _past_water(town, at: Vector2, b: Vector2, c: Dictionary) -> bool:
	var dir: Vector2 = (b - at).normalized()
	var d: float = 1.0

	while d < at.distance_to(b):
		if town._wet(at + dir * d):
			return ((c["b"] as Vector2) - at).dot(dir) > d

		d += 1.0

	return true


# The best crossing of the water ahead of `at` toward `b` (R-NPC-TOWN-ROADS: "only cross at the nearest shallowest shortest crossing"). Pax
# looks along the bank: on each heading within 90 degrees of the way to b (every 15), he walks out to the water, up to roads.cross_search_m;
# from 2 m short of it (the near bank) he tries the headings within 45 degrees of the way on to b and measures the wet span (1 m steps). A
# crossing holds a bridge: the span at most roads.cross_span_m (the 20 m deck less roads.cross_land_m of bank each side), the far bank dry for
# water_clear_m, the water no faster than the stone bridge takes. Score: span + 2 x deepest + 0.2 x the walk along the bank; lowest wins.
# {"a": near bank, "b": far bank, "span", "deep", "flow"} or {}.
static func _crossing(town, at: Vector2, b: Vector2) -> Dictionary:
	var rc: Dictionary = town.cfg.get("roads", {})
	var search: float = float(rc.get("cross_search_m", 150.0))
	var span_most: float = float(rc.get("cross_span_m", 16.0))
	var land: float = float(rc.get("cross_land_m", 2.0))
	var clear: float = float(rc.get("water_clear_m", 15.0))
	var flow_most: float = float(rc.get("cross_flow_max", 5.0))
	var straight: float = (b - at).angle()
	var best: Dictionary = {}
	var best_score: float = INF

	for i in range(-6, 7):
		var dir: Vector2 = Vector2.from_angle(straight + deg_to_rad(15.0 * float(i)))
		var shore: float = -1.0
		var d: float = 1.0

		while d <= search:
			if town._wet(at + dir * d):
				shore = d
				break

			d += 1.0

		if shore < 0.0:
			continue

		var near: Vector2 = at + dir * maxf(shore - land, 0.0)

		for j in range(-3, 4):
			var cdir: Vector2 = Vector2.from_angle(snappedf((b - near).angle(), deg_to_rad(15.0)) + deg_to_rad(15.0 * float(j)))   # on the bridge's 15 degree turns (BridgeRules.yaw_of_look)
			var wet_from: float = -1.0
			var wet_to: float = -1.0
			var deep: float = 0.0
			var flow: float = 0.0
			var e: float = 0.0

			while e <= land * 2.0 + span_most + 1.0:
				var p: Vector2 = near + cdir * e

				if town._wet(p):
					if wet_from < 0.0:
						wet_from = e

					deep = maxf(deep, float(town.water_depth.call(town._v3(p))))
				elif wet_from >= 0.0:
					wet_to = e
					break

				e += 1.0

			if wet_from < 0.0 or wet_to < 0.0:
				continue

			# The banks to 1/16 m (review #3073 lane: on 1 m steps a 15 degree span read as short as the square one, and the bridge went
			# across at a slant; the shortest crossing is square to the bank).
			wet_from = _bank_edge(town, near, cdir, wet_from - 1.0, wet_from, true)
			wet_to = _bank_edge(town, near, cdir, wet_to - 1.0, wet_to, false)

			if wet_to - wet_from > span_most:
				continue

			var far: Vector2 = near + cdir * (wet_to + land)
			var dry: bool = true

			for s in [clear / 3.0, clear * 2.0 / 3.0, clear]:
				dry = dry and not town._wet(far + cdir * s)

			if not dry or near.distance_to(far) > float(rc.get("cross_deck_most", 20.0)):
				continue

			var score: float = (wet_to - wet_from) + 2.0 * deep + 0.2 * maxf(shore - land, 0.0)

			if score >= best_score:
				continue

			# The flow only for a crossing that would win (review of #3102: a flow read builds a water block; read on every wet metre beside a
			# wide river it cost seconds on the bank walk).
			if town.items != null and "water_flow_at" in town.items and (town.items.water_flow_at as Callable).is_valid():
				var f_e: float = wet_from

				while f_e <= wet_to:
					flow = maxf(flow, float(town.items.water_flow_at.call(town._v3(near + cdir * f_e))))
					f_e += 2.0

			if flow <= flow_most:
				best_score = score
				best = {"a": near, "b": far, "span": wet_to - wet_from, "deep": deep, "flow": flow}

	return best


# Where the water starts (into_wet: dry at lo, wet at hi) or ends (wet at lo, dry at hi) between lo and hi m along dir from `from`: 4 halvings.
static func _bank_edge(town, from: Vector2, dir: Vector2, lo: float, hi: float, into_wet: bool) -> float:
	for _n in 4:
		var mid: float = (lo + hi) * 0.5

		if town._wet(from + dir * mid) == into_wet:
			hi = mid
		else:
			lo = mid

	return hi


# The flow at the first water on the straight way from `at` to `b` is under roads.river_flow_min (a lake or a pond: still water), or no flow is
# known (no water sim). Dave 26 Dec 2026: a lake is gone round; a river too wide to bridge is followed upstream (_upriver).
static func _still(town, at: Vector2, b: Vector2) -> bool:
	var w: Vector2 = _first_wet(town, at, b)

	if w == Vector2.INF or town.items == null or not ("water_flow_at" in town.items) or not (town.items.water_flow_at as Callable).is_valid():
		return true

	return float(town.items.water_flow_at.call(town._v3(w))) < float(town.cfg.get("roads", {}).get("river_flow_min", 0.05))


# The first wet point on the straight way from `at` to `b` (`every` m steps, out to roads.cross_search_m, or all the way when `all_way`),
# or Vector2.INF.
static func _first_wet(town, at: Vector2, b: Vector2, all_way: bool = false, every: float = 1.0) -> Vector2:
	var dir: Vector2 = (b - at).normalized()
	var d: float = every

	while d <= (at.distance_to(b) if all_way else minf(at.distance_to(b), float(town.cfg.get("roads", {}).get("cross_search_m", 150.0)))):
		if town._wet(at + dir * d):
			return at + dir * d

		d += every

	return Vector2.INF


# Dave 26 Dec 2026: "make it just follow upriver until its narrow enough to bridge". The water ahead is too wide to bridge: the road goes
# along the bank upstream (the side where the ground rises), step_m pieces, keeping water_clear_m from the water (it hugs the bank: the
# heading nearest the water that is dry and clear), and looks for a crossing (_crossing) every second piece that takes it over the river
# beside the walk (the far bank on the water's side). At most roads.river_follow_m. {"pts": the bank points, "c": the crossing}, {"pts"} when the way to b is clear of
# water (the walk went round the water's end), or {} (none found: the caller goes round or the road ends).
static func _upriver(town, at: Vector2, b: Vector2) -> Dictionary:
	var rc: Dictionary = town.cfg.get("roads", {})
	var step: float = float(rc.get("step_m", 25.0))
	var clear: float = float(rc.get("water_clear_m", 15.0))
	var w: Vector2 = _first_wet(town, at, b)

	if w == Vector2.INF:
		return {}

	var to_w: Vector2 = (w - at).normalized()
	var left: Vector2 = to_w.rotated(PI * 0.5)
	var hl: float = _level(town, w + to_w * 5.0 + left * step * 2.0, at + left * step * 2.0)
	var hr: float = _level(town, w + to_w * 5.0 - left * step * 2.0, at - left * step * 2.0)
	var dir: Vector2 = left if hl >= hr else -left   # upstream: the higher water surface (the river comes down from it); dry there: the bank's ground
	var side: float = signf(dir.cross(to_w))   # the water's side of the walk: + to the left of the heading
	var heading: float = dir.angle()
	var pos: Vector2 = at
	var pts: Array = []

	for n in int(float(rc.get("river_follow_m", 3000.0)) / step):
		var found: bool = false

		for j in 13:   # from 90 degrees toward the water to 90 degrees away from it: the first dry, clear heading hugs the bank
			var ang: float = heading + side * deg_to_rad(90.0 - 15.0 * float(j))
			var nxt: Vector2 = pos + Vector2.from_angle(ang) * step

			if town._wet(nxt) or not town._dry_way(pos, nxt) or town._water_gap(nxt, clear) < clear:   # dry every 5 m: no stream slips under
				continue

			pos = nxt
			heading = ang
			found = true
			break

		if not found:
			return {}

		pts.append(pos)

		if _first_wet(town, pos, b, true, 2.0) == Vector2.INF:
			return {"pts": pts}   # past the water's end (its source, or round a lake): the road goes on with no bridge

		if n % 2 == 1:
			var c: Dictionary = town._crossing(pos, b)

			if not c.is_empty() and ((c["b"] as Vector2) - pos).dot(Vector2.from_angle(heading + side * PI * 0.5)) > clear + 1.0:
				return {"pts": pts, "c": c}   # it crosses the river beside the walk (its far bank on the water's side), not a stream ahead

	return {}


# The water surface at `wet_p` (ground + depth), or the ground at `dry_p` when `wet_p` is dry.
static func _level(town, wet_p: Vector2, dry_p: Vector2) -> float:
	return _height(town, wet_p) + float(town.water_depth.call(town._v3(wet_p))) if town._wet(wet_p) else _height(town, dry_p)


static func _height(town, p: Vector2) -> float:
	return float(town.ground_height.call(p.x, p.y)) if town.ground_height.is_valid() else 0.0

extends RefCounted
# Route helpers for ServerTown._route (Dave 26 Dec 2026: "remember roads can go over water if we can build a bridge over it"): a way round
# the water against a bridge. Static funcs; `town` is the ServerTown.

static var surveys: Dictionary = {}  # survey key -> {"x0", "z0", "cell", "nx", "nz", "wet": PackedByteArray, "h": PackedFloat32Array, "i": cells done}
static var _grid: Dictionary = {}    # the finished survey the running _route call reads ({}: none, every read is the world's own)
static var _memo: Dictionary = {}   # water read at a quarter metre -> wet, kept for one _route call (begin to end); a road plan looks at the same
static var _on: bool = false        # points many times (A* clearances, bank walks, crossings)
static var timed_out: bool = false   # the last _route call stopped at roads.plan_ms (its caller surveys the ground and plans again later)
static var _cap: bool = false
static var _t0: int = 0
static var _gx0: float = 0.0       # the running call's survey, read once at begin (review of #3102: Lane A 9a4ff648, the plan from a
static var _gz0: float = 0.0       # survey took 1206 ms with only 5054 raw reads; each cell look read five dictionary keys)
static var _gcell: float = 1.0
static var _gnx: int = 0
static var _gnz: int = 0
static var _gwet: PackedByteArray = PackedByteArray()
static var _gh: PackedFloat32Array = PackedFloat32Array()
static var cell_looks: int = 0     # survey cell looks since the last begin (the probe prints them)
static var parts_us: Dictionary = {}   # time in _detour, _crossing and _upriver since the last begin, µs (the probe prints it)
static var reads: int = 0           # raw water reads and their time since the last begin (the probe prints them)
static var read_us: int = 0


static func begin(grid: Dictionary = {}, cap: bool = false) -> void:
	_grid = grid
	_cap = cap and grid.is_empty()
	cell_looks = 0
	parts_us = {"detour": 0, "crossing": 0, "upriver": 0}

	if not grid.is_empty():
		_gx0 = float(grid["x0"])
		_gz0 = float(grid["z0"])
		_gcell = float(grid["cell"])
		_gnx = int(grid["nx"])
		_gnz = int(grid["nz"])
		_gwet = grid["wet"]
		_gh = grid["h"]

	_t0 = Time.get_ticks_msec()
	timed_out = false
	_memo = {}
	_on = true
	reads = 0
	read_us = 0


# True once a capped _route call (no survey) has run past roads.plan_ms (default 300): the plan stops, short, and timed_out says so.
static func late(town) -> bool:
	if _cap and not timed_out and Time.get_ticks_msec() - _t0 > int(town.cfg.get("roads", {}).get("plan_ms", 300)):
		timed_out = true

	return timed_out


static func end() -> void:
	_grid = {}
	_memo = {}
	_on = false
	_gwet = PackedByteArray()
	_gh = PackedFloat32Array()


# ServerTown._wet: water deeper than 5 cm at p: the survey's nearest cell when the running _route call has one and p is inside it.
static func wet(town, p: Vector2) -> bool:
	if not town.water_depth.is_valid():
		return false

	var k: int = _cell(p)

	if k >= 0:
		return _gwet[k] == 1

	return wet_exact(town, p)


# The world's own water read at p (a bridge's bank edges are measured with it, never with the survey's cells); inside a _route call it is
# kept by its quarter metre.
static func wet_exact(town, p: Vector2, keep: bool = true) -> bool:
	if not town.water_depth.is_valid():
		return false

	var key: Vector2i = Vector2i(roundi(p.x * 4.0), roundi(p.y * 4.0))
	keep = keep and _on

	if keep and _memo.has(key):
		return _memo[key]

	var t0: int = Time.get_ticks_usec()
	var w: bool = float(town.water_depth.call(town._v3(p))) > 0.05
	reads += 1
	read_us += Time.get_ticks_usec() - t0

	if keep:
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
		if wet(town, at + dir * d):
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
	var t0: int = Time.get_ticks_usec()
	var out: Dictionary = _crossing_run(town, at, b)
	parts_us["crossing"] = int(parts_us.get("crossing", 0)) + Time.get_ticks_usec() - t0
	return out


static func _crossing_run(town, at: Vector2, b: Vector2) -> Dictionary:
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
		var shore: float = _shore(town, at, dir, search, 1.0)

		if shore < 0.0:
			continue

		var near_d: float = maxf(shore - land, 0.0)

		for _n in 20:   # a survey's shore can be a cell late: the bridge's near end on the world's dry ground, land m from the water (review of #3102)
			if near_d <= 0.0 or not wet_exact(town, at + dir * near_d, false):
				break

			near_d = maxf(near_d - 1.0, 0.0) if wet_exact(town, at + dir * (near_d - 1.0), false) else maxf(near_d - land, 0.0)

		var near: Vector2 = at + dir * near_d

		for j in range(-3, 4):
			var cdir: Vector2 = Vector2.from_angle(snappedf((b - near).angle(), deg_to_rad(15.0)) + deg_to_rad(15.0 * float(j)))   # on the bridge's 15 degree turns (BridgeRules.yaw_of_look)
			var wet_from: float = -1.0
			var wet_to: float = -1.0
			var deep: float = 0.0
			var flow: float = 0.0
			var e: float = 0.0

			while e <= land * 2.0 + span_most + 1.0:
				var p: Vector2 = near + cdir * e

				if wet(town, p):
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
			var win: float = maxf(float(_grid.get("cell", 1.0)), 1.0) if _on else 1.0   # a survey cell's doubt either side, measured on the world's own reads
			var mid_e: float = (wet_from + wet_to) * 0.5
			wet_from = _bank_edge(town, near, cdir, maxf(wet_from - win, 0.0), minf(wet_from + win - 1.0, mid_e), true)
			wet_to = _bank_edge(town, near, cdir, maxf(wet_to - win, mid_e), wet_to + win - 1.0, false)

			if wet_to - wet_from > span_most or not wet_exact(town, near + cdir * (wet_from + wet_to) * 0.5, false):
				continue   # too wide, or a survey cell's water the world does not have (review of #3102: a bridge over dry ground)

			var far: Vector2 = near + cdir * (wet_to + land)
			var dry: bool = true

			for s in [clear / 3.0, clear * 2.0 / 3.0, clear]:
				dry = dry and not wet(town, far + cdir * s)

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


# Where the water starts (into_wet: dry at lo, wet at hi) or ends (wet at lo, dry at hi) between lo and hi m along dir from `from`: 6 halvings, on the world's own reads.
static func _bank_edge(town, from: Vector2, dir: Vector2, lo: float, hi: float, into_wet: bool) -> float:
	for _n in 6:
		var mid: float = (lo + hi) * 0.5

		if wet_exact(town, from + dir * mid, false) == into_wet:   # not the quarter-metre memo (review of #3102: a slant bridge)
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
	var d: float = _shore(town, at, dir, at.distance_to(b) if all_way else minf(at.distance_to(b), float(town.cfg.get("roads", {}).get("cross_search_m", 150.0))), every)
	return Vector2.INF if d < 0.0 else at + dir * d


# The first wet point from `at` along dir, on `every` m steps out to `most` m: its distance, or -1. With a survey it strides 0.7 of a cell
# (a ray can pass a cell's corner; bridge_missed checks each piece on the world's reads after) and steps back to the `every` step (Lane A probe d12def3f: _crossing 520 ms).
static func _shore(town, at: Vector2, dir: Vector2, most: float, every: float) -> float:
	var stride: float = maxf(_gcell * 0.7, every) if _on and not _grid.is_empty() else every   # Lane A be4fbc51: a floor to the `every` step kept 2 m
	var d: float = every

	while d <= most:
		if wet(town, at + dir * d):
			while d - every >= every and wet(town, at + dir * (d - every)):
				d -= every

			return d

		d += stride if _cell(at + dir * d) >= 0 else every   # outside the survey, the world's own reads at the caller's step

	return -1.0


# Dave 26 Dec 2026: "make it just follow upriver until its narrow enough to bridge". The water ahead is too wide to bridge: the road goes
# along the bank upstream (the side where the ground rises), step_m pieces, keeping water_clear_m from the water (it hugs the bank: the
# heading nearest the water that is dry and clear), and looks for a crossing (_crossing) every second piece that takes it over the river
# beside the walk (the far bank on the water's side). At most roads.river_follow_m. {"pts": the bank points, "c": the crossing}, {"pts"} when the way to b is clear of
# water (the walk went round the water's end), or {} (none found: the caller goes round or the road ends).
static func _upriver(town, at: Vector2, b: Vector2) -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	var out: Dictionary = _upriver_run(town, at, b)
	parts_us["upriver"] = int(parts_us.get("upriver", 0)) + Time.get_ticks_usec() - t0
	return out


static func _upriver_run(town, at: Vector2, b: Vector2) -> Dictionary:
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
		if late(town):
			return {}

		var found: bool = false

		for j in 13:   # from 90 degrees toward the water to 90 degrees away from it: the first dry, clear heading hugs the bank
			var ang: float = heading + side * deg_to_rad(90.0 - 15.0 * float(j))
			var nxt: Vector2 = pos + Vector2.from_angle(ang) * step

			if wet(town, nxt) or not _dry_way(town, pos, nxt) or town._water_gap(nxt, clear) < clear:   # dry every 5 m: no stream slips under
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

		if n % 2 == 1 and not _too_wide(town, pos, heading + side * PI * 0.5):   # Lane A probe be4fbc51: the walk's crossings were 450 ms
			var c: Dictionary = _crossing(town, pos, b)

			if not c.is_empty() and ((c["b"] as Vector2) - pos).dot(Vector2.from_angle(heading + side * PI * 0.5)) > clear + 1.0:
				return {"pts": pts, "c": c}   # it crosses the river beside the walk (its far bank on the water's side), not a stream ahead

	return {}


# True when the water beside the walk (from `pos` on the heading `ang` and 15 degrees either side) is wider than any bridge: cross_span_m
# and a survey cell's doubt either side (_crossing measures its banks within one cell). A cheap look before _crossing's 91 rays.
# shortcut: a narrows shorter than two walk steps and off these rays is passed (gate review of 9bce8a9d). Rays at 60 degrees were tried
# (#3109): they met small side streams, the walk took their crossings and the plan took 1 s again (Lane A 3eadbc73, 3ebab63f).
static func _too_wide(town, pos: Vector2, ang: float) -> bool:
	var rc: Dictionary = town.cfg.get("roads", {})
	var most: float = float(rc.get("cross_span_m", 16.0)) + 2.0 * (maxf(_gcell, 1.0) if _on and not _grid.is_empty() else 1.0) + 1.0

	for k in [-1.0, 0.0, 1.0]:
		var dir: Vector2 = Vector2.from_angle(ang + deg_to_rad(15.0) * k)
		var s: float = _shore(town, pos, dir, float(rc.get("cross_search_m", 150.0)), 1.0)

		if s < 0.0:
			return false

		var e: float = s

		while e - s <= most and wet(town, pos + dir * e):
			e += 1.0

		if e - s <= most:
			return false

	return true


# The water surface at `wet_p` (ground + depth), or the ground at `dry_p` when `wet_p` is dry.
static func _level(town, wet_p: Vector2, dry_p: Vector2) -> float:
	return height(town, wet_p) + float(town.water_depth.call(town._v3(wet_p))) if wet(town, wet_p) else height(town, dry_p)


# The ground at p: from the survey the running _route call reads (its nearest cell), else the ground's own read.
static func height(town, p: Vector2) -> float:
	var k: int = _cell(p)

	if k >= 0:
		return _gh[k]

	return float(town.ground_height.call(p.x, p.y)) if town.ground_height.is_valid() else 0.0


# A way round the water from `at` to `b` on dry ground (review #3073: the route with the fewest crossings wins): A* on a grid of step_m
# cells from `at` (8 neighbours, a binary heap; a cell is dry and keeps water_clear_m from the water, looked at on 8 headings; a step is dry
# every 5 m along, so a narrow stream does not slip through; the cells by `at`, and by `b` for a water road, are excepted), only inside the
# ellipse where the way is at most roads.detour_x times the straight line. One _route call looks at roads.detour_cells cells at most in
# all its searches (ServerTown._detour_left: the tick's cost). A step's cost: its length, x 2 over the 1 in max_slope_in slope. The points after `at`
# up to `b`, or [] (no way round: the road crosses).
static func _detour(town, at: Vector2, b: Vector2, to_water: bool) -> Array:
	var t0: int = Time.get_ticks_usec()
	var out: Array = _detour_run(town, at, b, to_water)
	parts_us["detour"] = int(parts_us.get("detour", 0)) + Time.get_ticks_usec() - t0
	return out


static func _detour_run(town, at: Vector2, b: Vector2, to_water: bool) -> Array:
	var rc: Dictionary = town.cfg.get("roads", {})
	var step: float = float(rc.get("step_m", 25.0))
	var clear: float = float(rc.get("water_clear_m", 15.0))
	var most: float = at.distance_to(b) * town._detour_x + step
	var slope_most: float = 1.0 / float(rc.get("max_slope_in", 8.0))
	var ok: Dictionary = {}     # Vector2i -> bool (dry and clear of the water)
	var cost: Dictionary = {Vector2i.ZERO: 0.0}
	var came: Dictionary = {}
	var shut: Dictionary = {}   # cells taken off the heap
	var heap: Array = []        # [f, Vector2i], the lowest f first (_heap_push, _heap_pop)
	_heap_push(heap, at.distance_to(b), Vector2i.ZERO)

	while not heap.is_empty() and town._detour_left > 0 and not late(town):
		var c: Vector2i = _heap_pop(heap)

		if shut.has(c):
			continue

		shut[c] = true
		var cp: Vector2 = at + Vector2(c) * step

		if cp.distance_to(b) <= step:
			var way: Array = [b]

			while came.has(c):
				c = came[c]

				if c != Vector2i.ZERO:
					way.push_front(at + Vector2(c) * step)

			return way

		var y0: float = height(town, cp)

		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var n: Vector2i = c + Vector2i(dx, dz)

				if (dx == 0 and dz == 0) or shut.has(n):
					continue

				var np: Vector2 = at + Vector2(n) * step

				if at.distance_to(np) + np.distance_to(b) > most:
					continue

				if not ok.has(n):
					town._detour_left -= 1
					var free: bool = not wet(town, np)
					var by_end: bool = np.distance_to(at) <= clear + step or (to_water and np.distance_to(b) <= clear + step)

					if free and not by_end:
						for k in 8:
							free = free and not wet(town, np + Vector2.from_angle(TAU * float(k) / 8.0) * clear)

					ok[n] = free

				if not bool(ok[n]) or not _dry_way(town, cp, np):
					continue

				var seg_m: float = cp.distance_to(np)
				var rise: float = absf(height(town, np) - y0) / seg_m
				var g: float = float(cost[c]) + seg_m * (2.0 if rise > slope_most else 1.0)

				if not cost.has(n) or g < float(cost[n]):
					cost[n] = g
					came[n] = c
					_heap_push(heap, g + np.distance_to(b), n)

	return []


# Dry every 5 m from a to b (the ends are looked at by the caller).
static func _dry_way(town, a: Vector2, b: Vector2) -> bool:
	var n: int = maxi(ceili(a.distance_to(b) / 5.0), 1)

	for i in range(1, n):
		if wet(town, a.lerp(b, float(i) / float(n))):
			return false

	return true


# A binary min-heap of [f, value] pairs in an Array (_detour).
static func _heap_push(heap: Array, f: float, v: Variant) -> void:
	heap.append([f, v])
	var i: int = heap.size() - 1

	while i > 0:
		var up: int = (i - 1) >> 1

		if float(heap[up][0]) <= f:
			break

		var tmp: Array = heap[up]
		heap[up] = heap[i]
		heap[i] = tmp
		i = up


static func _heap_pop(heap: Array) -> Variant:
	var top: Variant = heap[0][1]
	var last: Array = heap.pop_back()

	if heap.is_empty():
		return top

	heap[0] = last
	var i: int = 0

	while true:
		var l: int = i * 2 + 1
		var m: int = i

		if l < heap.size() and float(heap[l][0]) < float(heap[m][0]):
			m = l

		if l + 1 < heap.size() and float(heap[l + 1][0]) < float(heap[m][0]):
			m = l + 1

		if m == i:
			break

		var tmp: Array = heap[m]
		heap[m] = heap[i]
		heap[i] = tmp
		i = m

	return top


# ServerTown: a main road's plan (_route with crossings), capped at roads.plan_ms: past it, Pax's survey of the way starts (survey) and
# timed_out stays set for the caller. From a finished survey, each piece is checked on the world's own reads and water that fell between
# the survey's cells gets a bridge (bridge_missed, review of #3102). The survey goes once the plan is done.
static func plan(town, a: Vector2, b: Vector2, to_water: bool, far: bool, skey: String) -> Array:
	var grid: Dictionary = ready(skey, a, b)
	var pts: Array = town._route(a, b, to_water, true, far, grid, true)

	if timed_out:
		survey(town, skey, a, b, far)
		return pts

	if not grid.is_empty():
		pts = bridge_missed(town, pts)   # water between the survey's cells

	surveys.erase(skey)
	return pts


# The survey cell index of p in the running call's survey, or -1 (no survey, or p outside it).
static func _cell(p: Vector2) -> int:
	if not _on or _grid.is_empty():
		return -1

	var i: int = roundi((p.x - _gx0) / _gcell)
	var j: int = roundi((p.y - _gz0) / _gcell)

	if i < 0 or j < 0 or i >= _gnx or j >= _gnz:
		return -1

	cell_looks += 1
	return j * _gnx + i


# Pax surveys a road's ground before he plans it (R-NPC-TOWN-ROADS: "its ok to have pax survey the potential road first"; review of #3102:
# Lane A probe 070f67bf, a far plan read the water 126k times, 4.4 s on the server tick). The square round the way from `a` to `b` that holds
# its way-round ellipse (detour_x, or far_detour_x when `far`), on roads.survey_m cells (wider when it would pass roads.survey_cells): each
# cell's water (wet or dry) and ground, roads.survey_ms of reads a call; survey_tick goes on each tick, ready() gives it once finished.
# Started only when a plan ran past roads.plan_ms (a plan that is fast enough never waits). A new way under the same key starts again.
static func survey(town, key: String, a: Vector2, b: Vector2, far: bool) -> void:
	var rc: Dictionary = town.cfg.get("roads", {})
	var way: String = "%s|%d,%d|%d,%d|%s" % [key, roundi(a.x), roundi(a.y), roundi(b.x), roundi(b.y), str(far)]
	var s: Dictionary = surveys.get(key, {})

	s["owner"] = town.get_instance_id()   # a reloaded ServerTown takes its survey on (review of #3102)

	if str(s.get("way", "")) != way:
		var x: float = float(rc.get("far_detour_x", 2.0) if far else rc.get("detour_x", 2.0))
		var half: float = a.distance_to(b) * x * 0.5 + float(rc.get("step_m", 25.0)) + float(rc.get("water_clear_m", 15.0))
		var cell: float = maxf(float(rc.get("survey_m", 4.0)), 2.0 * half / sqrt(float(rc.get("survey_cells", 400000))))
		var n: int = ceili(2.0 * half / cell) + 1
		var mid: Vector2 = (a + b) * 0.5
		var wet_cells: PackedByteArray = PackedByteArray()
		var heights: PackedFloat32Array = PackedFloat32Array()
		wet_cells.resize(n * n)
		heights.resize(n * n)
		s = {"way": way, "owner": town.get_instance_id(), "x0": mid.x - half, "z0": mid.y - half, "cell": cell, "nx": n, "nz": n, "wet": wet_cells, "h": heights, "i": 0}
		surveys[key] = s

	_fill(town, s)


# True while this ServerTown's survey under `key` is not finished (its plan waits; survey_tick goes on with it).
static func pending(town, key: String) -> bool:
	var s: Dictionary = surveys.get(key, {})
	return not s.is_empty() and int(s["owner"]) == town.get_instance_id() and int(s["i"]) < int(s["nx"]) * int(s["nz"])


# A plan from a survey, checked every half metre of each piece (not its crossings) on the world's own reads (review of #3102): water that
# fell between the survey's cells (a stream narrower than a cell) gets a bridge on that piece (its banks to 1/16 m, cross_land_m of land
# each side); too wide (cross_span_m), too fast (cross_flow_max), cross_most crossings already, or water past the piece's end: the road
# stops before it. Returns the points; town._route_cross gets the crossings with their new piece numbers.
static func bridge_missed(town, pts: Array) -> Array:
	var rc: Dictionary = town.cfg.get("roads", {})
	var land: float = float(rc.get("cross_land_m", 2.0))
	var bridged: Dictionary = {}
	var cross: Array = []
	var out: Array = [pts[0]]

	for c in town._route_cross:
		bridged[int(c["k"])] = c

	for k in pts.size() - 1:
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[k + 1]

		if bridged.has(k):
			bridged[k]["k"] = out.size() - 1
			cross.append(bridged[k])
			out.append(b)
			continue

		var dir: Vector2 = (b - a).normalized()
		var length: float = a.distance_to(b)
		var d: float = 0.5
		var from_d: float = 0.0

		while d <= length:
			if wet_exact(town, a + dir * d, false):
				var e: float = d
				var deep: float = 0.0

				while e <= length + 0.5 and wet_exact(town, a + dir * e, false):
					deep = maxf(deep, float(town.water_depth.call(town._v3(a + dir * e))))
					e += 0.5

				var w0: float = _bank_edge(town, a, dir, d - 0.5, d, true)
				var w1: float = _bank_edge(town, a, dir, e - 0.5, e, false)
				var ca: Vector2 = a + dir * maxf(w0 - land, from_d)
				var cdir: Vector2 = Vector2.from_angle(snappedf(dir.angle(), deg_to_rad(15.0)))   # on the bridge's 15 degree turns (BridgeRules.yaw_of_look)
				var cb: Vector2 = ca + cdir * (minf(w1 + land, length) - maxf(w0 - land, from_d)) / maxf(cdir.dot(dir), 0.9)
				var mid: Vector3 = town._v3(a + dir * (w0 + w1) * 0.5)
				var flow: float = float(town.items.water_flow_at.call(mid)) if town.items != null and "water_flow_at" in town.items and (town.items.water_flow_at as Callable).is_valid() else 0.0

				if ca.distance_to(out.back()) > 0.5:
					out.append(ca)

				if w1 - w0 > float(rc.get("cross_span_m", 16.0)) or e > length or flow > float(rc.get("cross_flow_max", 5.0)) or cross.size() >= int(rc.get("cross_most", 6)) \
						or wet_exact(town, cb, false):
					town._route_cross = cross
					return out   # the road stops at this bank

				cross.append({"k": out.size() - 1, "a": out.back(), "b": cb, "span": w1 - w0, "deep": deep, "flow": flow})
				out.append(cb)
				a = cb   # the scan goes on along the road's own line from the far end to b (re-review of #3102)
				dir = (b - a).normalized()
				length = a.distance_to(b)
				from_d = 0.0
				d = 0.0

			d += 0.5

		if (out.back() as Vector2).distance_to(b) > 0.01:
			out.append(b)

	town._route_cross = cross
	return out


# The finished survey of the way from `a` to `b` under `key`, or {} (none, not finished, or of another way).
static func ready(key: String, a: Vector2, b: Vector2) -> Dictionary:
	var s: Dictionary = surveys.get(key, {})

	if s.is_empty() or int(s["i"]) < int(s["nx"]) * int(s["nz"]) or not str(s["way"]).begins_with("%s|%d,%d|%d,%d|" % [key, roundi(a.x), roundi(a.y), roundi(b.x), roundi(b.y)]):
		return {}

	return s


# A road survey that is not finished goes on, one a tick (ServerTown's town tick; _extend_crossing asks only once a morning).
static func survey_tick(town) -> void:
	for s in surveys.values():
		if int(s["owner"]) == town.get_instance_id() and int(s["i"]) < int(s["nx"]) * int(s["nz"]):
			_fill(town, s)
			return


# roads.survey_ms of a survey's reads; true once every cell is read.
static func _fill(town, s: Dictionary) -> bool:
	var rc: Dictionary = town.cfg.get("roads", {})
	var total: int = int(s["nx"]) * int(s["nz"])
	var t0: int = Time.get_ticks_msec()
	var budget: int = int(rc.get("survey_ms", 30))
	var wet_cells: PackedByteArray = s["wet"]
	var heights: PackedFloat32Array = s["h"]
	var i: int = int(s["i"])

	while i < total and (i % 64 != 0 or Time.get_ticks_msec() - t0 < budget):
		var p: Vector2 = Vector2(float(s["x0"]) + float(i % int(s["nx"])) * float(s["cell"]), float(s["z0"]) + float(floori(float(i) / float(s["nx"]))) * float(s["cell"]))
		var was_on: bool = _on
		_on = false   # the world's own reads, not a running call's survey
		wet_cells[i] = 1 if wet_exact(town, p) else 0
		heights[i] = height(town, p)
		_on = was_on
		i += 1

	s["wet"] = wet_cells
	s["h"] = heights
	s["i"] = i
	return i >= total


# True while no piece of the open main road (River Rd in stage "fresh"; Mountain Rd and Quarry Rd in "mountain") can be worked: every one
# left waits (a bridge Pax could not lay today, a site with no goods today, a piece after one of those). Lane A 40-day 870be9a0 day 8: the
# Mountain Rd bridge waited and 5 of 12 hands stood idle for the day, while the road log hauls, the logging and the gathering waited for the
# road (one road at a time, Dave 25 Dec 2026). Then those orders go ahead until a piece can be worked again. Read once a take_order call.
static func road_stuck(town, t: Dictionary, stage: String) -> bool:
	if not stage in ["fresh", "mountain"]:
		return false

	if town._in_take and town._board_memo.has("stuck"):
		return bool(town._board_memo["stuck"])

	var keys: Array = ["fresh"] if stage == "fresh" else ["mountain", "quarry"]
	var started: bool = stage == "mountain" and not town._paths_open(t)   # a piece built, or River Rd done and no centre path open (a bridge as Mountain Rd's first piece, review #3110)
	var stuck: bool = true

	for job in t.get("jobs", []):
		if not keys.has(town._piece_key(t, job)):
			continue

		if str(job.get("state", "")) == "done":
			started = started or not bool(job.get("parked", false))
		elif not bool(job.get("parked", false)) and town._claimable(t, job):
			stuck = false
			break

	stuck = stuck and started

	if town._in_take:
		town._board_memo["stuck"] = stuck

	return stuck


# Whether a lot (rect: x, z, dir, half_l, half_w, as Pax lays it) comes within r of the line a-b (a road piece's centre line). Exact for the
# whole box, not its corners only (Dave 27 Dec 2026, live 15950: Pax's inn and shop plans lay over the roads; the old test read 8 points of
# the box's edge, and the inn's and smithy's lots were never tested). The line in the box's own frame, then the segment-to-box distance.
static func rect_near(rect: Dictionary, a: Vector2, b: Vector2, r: float) -> bool:
	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var u: Vector2 = Vector2.from_angle(float(rect["dir"]))
	var v: Vector2 = u.orthogonal()
	var h: Vector2 = Vector2(float(rect["half_l"]), float(rect["half_w"]))
	var la: Vector2 = Vector2((a - c).dot(u), (a - c).dot(v))
	var lb: Vector2 = Vector2((b - c).dot(u), (b - c).dot(v))
	var corners: Array = [Vector2(h.x, h.y), Vector2(h.x, -h.y), Vector2(-h.x, -h.y), Vector2(-h.x, h.y)]

	for k in 4:
		if Geometry2D.segment_intersects_segment(la, lb, corners[k], corners[(k + 1) % 4]) != null:
			return true   # the line crosses the box's edge

	var near: float = minf(_box_gap(la, h), _box_gap(lb, h))   # an end inside the box gives 0

	for q in corners:
		near = minf(near, Geometry2D.get_closest_point_to_segment(q, la, lb).distance_to(q))

	return near < r


# A point's distance from a box of half sizes h round the origin (0 inside).
static func _box_gap(p: Vector2, h: Vector2) -> float:
	return Vector2(maxf(absf(p.x) - h.x, 0.0), maxf(absf(p.y) - h.y, 0.0)).length()

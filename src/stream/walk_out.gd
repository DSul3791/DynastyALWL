extends RefCounted

# Can a player walk out from here (Dave 5 Dec 2026, R-PLAYER-UNSTUCK and R-BUILD-NO-WALL-IN)? A search over the ground in CELL_M squares from a
# start point, stopped by walls and other solid pieces (rects), tree trunks and boulders (solids) and ground too steep to step or jump up
# (height). It "gets out" when it reaches OUT_M from the start. The search goes outward first, so on open ground it is out in about
# OUT_M / CELL_M steps; only a closed ring costs the cells inside it. Used by unstuck (is the player really stuck? where is open ground?)
# and by building (would this piece shut another player in?). Pure: the server hands it the pieces, trees, rocks and ground height.
# shortcut: flat (one storey at a time, pieces within the caller's height band), water is read as its bed and a ring wider than OUT_M
# counts as open; revisit if players are found shut in by bigger rings or on upper floors.

const CELL_M := 0.5          # search square
const BODY_R_M := 0.3        # a player's body: pieces and trunks are grown by this, so a gap narrower than a body is no way through
const STEP_UP_M := 1.0       # ground higher than this from one square to the next is a climb no player makes (a jump is about this)
const OUT_M := 32.0          # this far from the start is out
const MOST_CELLS := 20000    # a search this big is taken as out (an open hillside maze): no player is called stuck on a guess
const SAMPLE_M := 0.2        # a step is checked this often: finer than the thinnest wall (0.25 m)
const BUCKET_M := 4.0

var _rects: Dictionary = {}    # Vector2i bucket -> Array of rect {x, z, hx, hz, cos, sin, door}
var _solids: Dictionary = {}   # Vector2i bucket -> Array of [x, z, r]
var _height: Callable          # (x, z) -> ground height, NAN unknown (read as level)
var _heights: Dictionary = {}  # Vector2i cell -> height, read once
var doors_open: bool = true    # a shut door is a way through (any player may open one); false: a door counts as a wall (is a spot inside a building?)
var last_seen: Dictionary = {} # the cells the last search went through (Vector2i -> true)


# rects: [{x, z, hx, hz, cos, sin, door: bool}] (structure_grid rects); solids: [[x, z, radius]]; height: (x, z) -> float.
func _init(rects: Array, solids: Array, height: Callable) -> void:
	for rect in rects:
		_put(_rects, float(rect["x"]), float(rect["z"]), maxf(float(rect["hx"]), float(rect["hz"])) * 1.5 + BODY_R_M, rect)

	for s in solids:
		_put(_solids, float(s[0]), float(s[1]), float(s[2]) + BODY_R_M, s)

	_height = height


func add_rect(rect: Dictionary) -> void:
	_put(_rects, float(rect["x"]), float(rect["z"]), maxf(float(rect["hx"]), float(rect["hz"])) * 1.5 + BODY_R_M, rect)


# Whether a player standing at `start` (flat x, z) can walk out to OUT_M from it.
func gets_out(start: Vector2, out_m: float = OUT_M) -> bool:
	last_seen = {}
	var first: Vector2i = _cell_of(start)
	var stack: Array = [first]
	last_seen[first] = true

	while not stack.is_empty():
		var cell: Vector2i = stack.pop_back()
		var here: Vector2 = start if cell == first else _centre(cell)

		if here.distance_to(start) >= out_m or last_seen.size() >= MOST_CELLS:
			return true

		var next: Array = []

		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var to: Vector2i = cell + Vector2i(dx, dz)

				if (dx == 0 and dz == 0) or last_seen.has(to):
					continue

				next.append(to)

		next.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _centre(a).distance_squared_to(start) < _centre(b).distance_squared_to(start))

		for to in next:   # nearest first onto the stack: the farthest is taken next, so the search heads outward
			if not last_seen.has(to) and _step_ok(here, cell, to):
				last_seen[to] = true
				stack.append(to)

	return false


# True when a body standing at p is clear of every piece, trunk and rock.
func clear_at(p: Vector2) -> bool:
	return not _blocked(p)


func _step_ok(from: Vector2, from_cell: Vector2i, to_cell: Vector2i) -> bool:
	var to: Vector2 = _centre(to_cell)
	var up: float = _h(to_cell) - _h(from_cell)

	if up > STEP_UP_M:
		return false

	var steps: int = maxi(1, int(ceil(from.distance_to(to) / SAMPLE_M)))

	for i in range(1, steps + 1):
		if _blocked(from.lerp(to, float(i) / float(steps))):
			return false

	return true


func _blocked(p: Vector2) -> bool:
	var key: Vector2i = Vector2i(int(floor(p.x / BUCKET_M)), int(floor(p.y / BUCKET_M)))

	for rect in _rects.get(key, []):
		if doors_open and bool(rect.get("door", false)):
			continue

		var dx: float = p.x - float(rect["x"])
		var dz: float = p.y - float(rect["z"])
		var lx: float = dx * float(rect["cos"]) - dz * float(rect["sin"])
		var lz: float = dx * float(rect["sin"]) + dz * float(rect["cos"])

		if absf(lx) < float(rect["hx"]) + BODY_R_M and absf(lz) < float(rect["hz"]) + BODY_R_M:
			return true

	for s in _solids.get(key, []):
		if Vector2(float(s[0]), float(s[1])).distance_to(p) < float(s[2]) + BODY_R_M:
			return true

	return false


func _h(cell: Vector2i) -> float:
	if not _heights.has(cell):
		var c: Vector2 = _centre(cell)
		var h: float = float(_height.call(c.x, c.y)) if _height.is_valid() else 0.0
		_heights[cell] = 0.0 if is_nan(h) else h

	return float(_heights[cell])


func _put(into: Dictionary, x: float, z: float, reach: float, row: Variant) -> void:
	for bx in range(int(floor((x - reach) / BUCKET_M)), int(floor((x + reach) / BUCKET_M)) + 1):
		for bz in range(int(floor((z - reach) / BUCKET_M)), int(floor((z + reach) / BUCKET_M)) + 1):
			var key: Vector2i = Vector2i(bx, bz)

			if not into.has(key):
				into[key] = []

			into[key].append(row)


static func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL_M)), int(floor(p.y / CELL_M)))


static func _centre(cell: Vector2i) -> Vector2:
	return Vector2((float(cell.x) + 0.5) * CELL_M, (float(cell.y) + 0.5) * CELL_M)


# Where a stuck player is set down: the nearest spot, ring by ring out to search_m, that is clear, passes `good` ((Vector2) -> bool: the
# server's own checks: not in rock, not under a roof or rock) and from which a search with every door shut gets out (so never inside a
# building or a closed yard). In the nearest ring that has one, the spot nearest `came_from` (the side the player came from).
# Vector2, or Vector2.INF when there is none.
func way_out(start: Vector2, came_from: Vector2, good: Callable, search_m: float = 24.0) -> Vector2:
	var keep: bool = doors_open
	doors_open = false
	var shut_in: Dictionary = {}   # cells a failed search went through: closed in, no spot there is tried
	var found: Vector2 = Vector2.INF
	var ring_m: float = 1.0

	while ring_m <= search_m and found == Vector2.INF:
		var spots: Array = []
		var n: int = maxi(16, int(ceil(TAU * ring_m / CELL_M)))

		for k in range(n):
			var a: float = TAU * float(k) / float(n)
			spots.append(start + Vector2(cos(a), sin(a)) * ring_m)

		spots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(came_from) < b.distance_squared_to(came_from))

		for spot in spots:
			if shut_in.has(_cell_of(spot)) or _blocked(spot) or not bool(good.call(spot)):
				continue

			if gets_out(spot):
				found = spot
				break

			shut_in.merge(last_seen)

		ring_m += 1.0

	doors_open = keep
	return found

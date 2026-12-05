extends RefCounted

# Dug-out ground that hangs in the air falls (Dave 5 Dec 2026, QA #46: "yes it needs to collapse if its not attached to the ground somewhere",
# R-WORLD-FLOATING-GROUND). Only ground joined to nothing falls: an overhang, a tunnel or cave roof and a mine shaft's roof are still joined to
# the hill and stay up (no cave-ins; the tunnel watch is a separate system, off). The server works it out after each dig, near the dig only.
#
# The ground is read as columns of solid spans (edited_ground.gd column_spans) every STEP_M: the generated ground under every edit is one span
# that runs down for ever, so it is held up, and so is everything joined to it through spans of neighbouring columns that overlap in height.
# Generated ground has no hanging bits in this reading (caves count as solid), so nothing natural ever falls, only what digs cut free.
# A piece that reaches REACH_M from the dig counts as held up (the walk never leaves that square, which bounds its cost).
# shortcut: caves read as solid, so ground cut free only by a natural cave stays up; revisit if a tester finds one.

const EditedGround := preload("res://src/stream/edited_ground.gd")

const STEP_M := 0.5            # columns this far apart (the ground's voxels are 1 m; a neck thinner than this between two columns can be missed)
const REACH_M := 8.0           # a piece reaching this far from the dig is taken as joined beyond it (bounds the cost)
const NEAR_M := 1.5            # a piece the dig cut free touches the dig: its columns lie within the dig's radius plus this
const MIN_SPAN_M := 0.1        # a sliver thinner than this is not drawn as ground: neither holds up nor falls
const MIN_JOIN_M := 0.05       # two neighbouring spans overlapping this much in height are joined
const DIG_R := 0.9             # the falling piece is dug away as spheres this wide, one per metre square and metre of height
const MAX_SPHERES := 120       # a piece needing more digs than this is left (one frame's edits; the ground log would fill)
const BUCKET_M := 2.0          # the operations are sorted into squares this wide, so a column reads only the few that reach it
const SPOIL_M3 := 1.5          # what falls comes out as one shovel stroke a this many cubic metres (as the pit trap's spoil_m3)


# The pieces of ground hanging free near a dig at `centre` of `radius`: `surface` (x, z) -> generated ground height, `ops` the saved digs and
# fills near ([kind 0 dig / 1 fill, centre, radius], oldest first, the new dig included). Each piece is {"columns": [[x, z, low, high]],
# "volume": m3, "centre": Vector3}.
static func floating(centre: Vector3, radius: float, surface: Callable, ops: Array) -> Array:
	var spans_of: Dictionary = {}   # Vector2i column -> Array of Vector2 spans
	var buckets: Dictionary = _buckets(ops)
	var seen: Dictionary = {}       # Vector3i (column x, z, span index) -> the number of the walk that reached it
	var pieces: Array = []
	var near: int = ceili((radius + NEAR_M) / STEP_M)
	var c0: Vector2i = Vector2i(roundi(centre.x / STEP_M), roundi(centre.z / STEP_M))

	for dz in range(-near, near + 1):
		for dx in range(-near, near + 1):
			var col: Vector2i = c0 + Vector2i(dx, dz)

			if Vector2(dx, dz).length() * STEP_M > radius + NEAR_M:
				continue

			var spans: Array = _spans(col, spans_of, buckets, surface)

			for i in spans.size():
				var sp: Vector2 = spans[i]

				# Only a span left hanging (not the ground that runs down for ever) at the dig's height can have been cut free by it.
				if is_inf(sp.x) or seen.has(Vector3i(col.x, col.y, i)) or sp.y < centre.y - radius - NEAR_M or sp.x > centre.y + radius + NEAR_M:
					continue

				var piece: Array = _flood(col, i, c0, spans_of, seen, seen.size() + 1, buckets, surface)

				if not piece.is_empty():
					pieces.append(_describe(piece))

	return pieces


# The dig spheres [centre, radius] that take a piece away: one column of DIG_R spheres per metre square it covers, a metre apart in height.
# Each square holds two by two columns and exactly the ground they stand for (a column is the STEP_M square round it).
static func cover(piece: Dictionary) -> Array:
	var cells: Dictionary = {}   # Vector2i metre square (from x - 0.25, z - 0.25) -> Vector2 (lowest low, highest high)

	for c in piece["columns"]:
		var key: Vector2i = Vector2i(floori(float(c[0]) + 0.25), floori(float(c[1]) + 0.25))
		var was: Vector2 = cells.get(key, Vector2(INF, -INF))
		cells[key] = Vector2(minf(was.x, float(c[2])), maxf(was.y, float(c[3])))

	var spheres: Array = []

	for key: Vector2i in cells:
		var span: Vector2 = cells[key]
		var n: int = maxi(1, ceili(span.y - span.x - 0.001))
		var step: float = (span.y - span.x) / float(n)

		for k in n:
			spheres.append([Vector3(float(key.x) + 0.25, span.x + step * (float(k) + 0.5), float(key.y) + 0.25), DIG_R])

	return spheres


# The shovel strokes a piece makes when it comes down (one a SPOIL_M3, at least one).
static func strokes(piece: Dictionary) -> int:
	return maxi(1, ceili(float(piece["volume"]) / SPOIL_M3))


# The operations by the BUCKET_M squares their discs reach, oldest first in each: a column reads only its own square's.
static func _buckets(ops: Array) -> Dictionary:
	var out: Dictionary = {}

	for op in ops:
		var c: Vector3 = op[1]
		var r: float = float(op[2])

		for bz in range(floori((c.z - r) / BUCKET_M), floori((c.z + r) / BUCKET_M) + 1):
			for bx in range(floori((c.x - r) / BUCKET_M), floori((c.x + r) / BUCKET_M) + 1):
				if not out.has(Vector2i(bx, bz)):
					out[Vector2i(bx, bz)] = []

				(out[Vector2i(bx, bz)] as Array).append(op)

	return out


static func _spans(col: Vector2i, spans_of: Dictionary, buckets: Dictionary, surface: Callable) -> Array:
	if spans_of.has(col):
		return spans_of[col]

	var x: float = float(col.x) * STEP_M
	var z: float = float(col.y) * STEP_M
	var ops: Array = buckets.get(Vector2i(floori(x / BUCKET_M), floori(z / BUCKET_M)), [])
	var s: float = float(surface.call(x, z))
	var kept: Array = []

	if is_nan(s):
		kept.append(Vector2(-INF, INF))   # ground not loaded here: taken as solid, so it holds up whatever reaches it
	else:
		for sp: Vector2 in EditedGround.column_spans(s, ops, x, z):
			if is_inf(sp.x) or sp.y - sp.x >= MIN_SPAN_M:
				kept.append(sp)

	spans_of[col] = kept
	return kept


# Every span joined to span `i` of column `col`: [] when any of them is held up (the ground that runs down for ever, the edge of the
# REACH_M square, or a span an earlier walk reached: that walk found it held up, or it would have taken this span too), else the piece as
# [column, span index, span] rows. `walk`: this walk's number, above every earlier one.
static func _flood(col: Vector2i, i: int, c0: Vector2i, spans_of: Dictionary, seen: Dictionary, walk: int, buckets: Dictionary, surface: Callable) -> Array:
	var reach: int = ceili(REACH_M / STEP_M)
	var piece: Array = []
	var todo: Array = [[col, i]]
	seen[Vector3i(col.x, col.y, i)] = walk

	while not todo.is_empty():
		var at: Array = todo.pop_back()
		var here: Vector2i = at[0]
		var sp: Vector2 = (spans_of[here] as Array)[int(at[1])]
		piece.append([here, int(at[1]), sp])

		if is_inf(sp.x) or absi(here.x - c0.x) >= reach or absi(here.y - c0.y) >= reach:
			return []   # held up; a later walk that meets a span this one marked knows it is held up too

		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = here + step
			var spans: Array = _spans(next, spans_of, buckets, surface)

			for j in spans.size():
				var other: Vector2 = spans[j]

				if minf(sp.y, other.y) - maxf(sp.x, other.x) < MIN_JOIN_M:
					continue

				var key: Vector3i = Vector3i(next.x, next.y, j)

				if seen.has(key):
					if int(seen[key]) != walk:
						return []
				else:
					seen[key] = walk
					todo.append([next, j])

	return piece


static func _describe(piece: Array) -> Dictionary:
	var columns: Array = []
	var volume: float = 0.0
	var sum: Vector3 = Vector3.ZERO

	for row in piece:
		var col: Vector2i = row[0]
		var sp: Vector2 = row[2]
		var at: Vector3 = Vector3(float(col.x) * STEP_M, (sp.x + sp.y) * 0.5, float(col.y) * STEP_M)
		var v: float = (sp.y - sp.x) * STEP_M * STEP_M
		columns.append([at.x, at.z, sp.x, sp.y])
		volume += v
		sum += at * v

	return {"columns": columns, "volume": volume, "centre": sum / maxf(volume, 0.0001)}

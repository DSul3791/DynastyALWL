extends RefCounted
# Route helpers for ServerTown._route (Dave 26 Dec 2026: "remember roads can go over water if we can build a bridge over it"): a way round
# the water against a bridge. Static funcs; `town` is the ServerTown.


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

extends RefCounted

# The one levelling rule for a building, for town crews (TownLots) and player foundations (ServerItems._level_under_foundation) alike.
# Dave, 1 Jan 2027 23:20Z: "my intention was that the blueprint gets perfectly level ground under it and the stairs and doors all land on
# reasonable land then the terrain heights surrounding for a reasonable distance should blend to create a blended buffer around the
# blueprint where the elevations join and smooth." This replaces his 27 Dec 2026 "level at least 10 m past the building, feathered".
# Coordinator picks for what he left open (1 Jan 2027): the buffer is as wide as the height step needs for an easy walking slope, 3 m to
# 8 m; a spot that needs more is refused as too steep; roads, water, other buildings and the foot of trees keep their height and the blend
# eases round them; cut and fill follow the normal digging rules (the callers' own soil rules).
# - The box (centre x, z; dir; half_l along dir, half_w across) holds the whole footprint with its stairs and doors (the caller's margin).
#   Every cell in it is at level_y.
# - Round it, a cell `gap` metres out takes lerp(level_y, ground, smoothstep(gap / W)), where W is the buffer width out through that cell
#   (reach: wide enough that no step is steeper than max_slope), clamped to min_w..max_w.
# - keep_m(p) is how far p is from the nearest thing that keeps its height (<= 0: on it). A cell nearer than its sphere plus keep_gap is
#   left; past that, the height eases back to the ground over W, so no step is left at a road's edge.
# - ok is false when an edge needs more than max_w ("steep"), when a box cell is on a kept thing ("kept"), or when the result has a step
#   between 1 m neighbours steeper than max_slope that the ground itself did not have ("steep").
# Pure: no world access; ground and keep_m are the callers' Callables.

const BOX_SPHERE_M := 2.5    # ServerItems.LEVEL_SPHERE_M: the cut and fill spheres under the box
const RING_SPHERE_M := 1.2   # ServerItems.GARDEN_FEATHER_SPHERE_M: the buffer's smaller spheres (a 2.5 m sphere is flatter than a slope)
const SLACK_M := 0.1         # a buffer cell within this of its target is left (ServerItems.GARDEN_FEATHER_SLACK_M)

const DEFAULTS := {"min_w": 3.0, "max_w": 8.0, "max_slope": 0.35, "keep_gap": 0.5}


static func _c(cfg: Dictionary, key: String) -> float:
	return float(cfg.get(key, DEFAULTS[key]))


# The cell at `at` in the box's own frame: Vector2(along, across).
static func local(box: Dictionary, at: Vector2) -> Vector2:
	return (at - Vector2(float(box["x"]), float(box["z"]))).rotated(-float(box["dir"]))


# How far `at` lies outside the box (0 inside).
static func gap(box: Dictionary, at: Vector2) -> float:
	var d: Vector2 = local(box, at)
	return Vector2(maxf(absf(d.x) - float(box["half_l"]), 0.0), maxf(absf(d.y) - float(box["half_w"]), 0.0)).length()


# The nearest point of the box's edge to `at` (at itself inside).
static func edge_point(box: Dictionary, at: Vector2) -> Vector2:
	var d: Vector2 = local(box, at)
	var e: Vector2 = Vector2(clampf(d.x, -float(box["half_l"]), float(box["half_l"])), clampf(d.y, -float(box["half_w"]), float(box["half_w"])))
	return Vector2(float(box["x"]), float(box["z"])) + e.rotated(float(box["dir"]))


# The buffer width out through `at` (outside the box), and whether it fits: [W, fits]. The steepest part of lerp(level_y, ground,
# smoothstep(gap / W)) is about 1.5 x (the height step at the buffer's middle) / W plus half the ground's own slope there, so W is
# 1.5 x |level_y - ground at W / 2| / (max_slope - ground slope / 2), found in a few rounds; clamped to min_w..max_w; fits when no more
# than max_w is needed.
static func reach(box: Dictionary, level_y: float, at: Vector2, ground: Callable, cfg: Dictionary = {}) -> Array:
	var e: Vector2 = edge_point(box, at)
	var out: Vector2 = (at - e).normalized() if at.distance_to(e) > 0.001 else Vector2.ZERO
	var slope: float = _c(cfg, "max_slope")
	var min_w: float = _c(cfg, "min_w")
	var max_w: float = _c(cfg, "max_w")
	var g0: float = float(ground.call(e.x, e.y))
	var w: float = min_w
	var need: float = 0.0

	for _round in 4:
		var mid: Vector2 = e + out * w * 0.5
		var far: Vector2 = e + out * w
		var rise: float = absf(float(ground.call(far.x, far.y)) - g0) / w
		need = 1.5 * absf(level_y - float(ground.call(mid.x, mid.y))) / maxf(slope - 0.5 * rise, 0.02)
		w = clampf(need, min_w, max_w * 2.0)

	return [clampf(need, min_w, max_w), need <= max_w + 0.001]


# One cell's target: [height, sphere radius], or [] when the cell is left as it is (past the buffer, near a kept thing, within SLACK_M).
# g: the ground at `at` (the caller reads it once); ground: Callable(x, z) -> float; keep_m: Callable(Vector2) -> float.
static func want(box: Dictionary, level_y: float, at: Vector2, g: float, ground: Callable, keep_m: Callable, cfg: Dictionary = {}) -> Array:
	return _want(box, level_y, at, g, reach(box, level_y, at, ground, cfg) if gap(box, at) > 0.0 else [0.0, true], keep_m, cfg)


static func _want(box: Dictionary, level_y: float, at: Vector2, g: float, wr: Array, keep_m: Callable, cfg: Dictionary) -> Array:
	var out: float = gap(box, at)
	var w: float = float(wr[0])

	if out > 0.0 and out >= w:
		return []   # past the buffer: no keep_m read (#3277 review: its cost)

	var k: float = float(keep_m.call(at)) if keep_m.is_valid() else INF

	if out <= 0.0:
		return [level_y, BOX_SPHERE_M] if k >= BOX_SPHERE_M + _c(cfg, "keep_gap") else ([level_y, RING_SPHERE_M] if k >= RING_SPHERE_M + _c(cfg, "keep_gap") else [])

	var h: float = lerpf(level_y, g, smoothstep(0.0, 1.0, out / w))
	var room: float = k - RING_SPHERE_M - _c(cfg, "keep_gap")

	if room < 0.0:
		return []

	h = lerpf(g, h, smoothstep(0.0, 1.0, room / w))   # toward a kept thing the buffer goes back to the ground

	if absf(h - g) < SLACK_M:
		return []

	return [h, RING_SPHERE_M]


# A PlacementRules._box row as a box of this file (its yaw turns the other way, PlacementRules._side).
static func box_rect(b: Array) -> Dictionary:
	return {"x": (b[0] as Vector2).x, "z": (b[0] as Vector2).y, "dir": -float(b[2]), "half_l": (b[1] as Vector2).x, "half_w": (b[1] as Vector2).y}


# How far `at` lies outside the nearest of the boxes (PlacementRules._box rows: [centre, half sizes, yaw, ...]; its yaw turns the other way,
# PlacementRules._side); 0 inside; INF with none.
static func boxes_gap(boxes: Array, at: Vector2) -> float:
	var best: float = INF

	for b in boxes:
		best = minf(best, gap(box_rect(b), at))

	return best


# The whole plan on a 1 m grid: {"ok", "why", "spots": [[x, z, height, radius], ...]}. The callers edit the spots with their own soil rules.
# kept_m (optional, else keep_m): what refuses a box cell as "kept" (a caller may leave out a trunk at the box edge that its tree rows fell;
# keep_m still keeps the cell's spheres off it).
static func targets(box: Dictionary, level_y: float, ground: Callable, keep_m: Callable, cfg: Dictionary = {}, kept_m: Callable = Callable()) -> Dictionary:
	var refuse: Callable = kept_m if kept_m.is_valid() else keep_m
	var max_w: float = _c(cfg, "max_w")
	var slope: float = _c(cfg, "max_slope")
	var hl: int = ceili(float(box["half_l"]) + max_w)
	var hw: int = ceili(float(box["half_w"]) + max_w)
	var dir: float = float(box["dir"])
	var centre: Vector2 = Vector2(float(box["x"]), float(box["z"]))
	var why: String = ""
	var cells: Dictionary = {}   # Vector2i -> [x, z, ground, final height]
	var spots: Array = []

	for i in range(-hl, hl + 1):
		for j in range(-hw, hw + 1):
			var at: Vector2 = centre + Vector2(float(i), float(j)).rotated(dir)
			var g: float = float(ground.call(at.x, at.y))
			var out: float = gap(box, at)

			if out <= 0.0 and refuse.is_valid() and float(refuse.call(at)) <= 0.0:
				why = "kept"   # a road, water or another building under the footprint

			var wr: Array = reach(box, level_y, at, ground, cfg) if out > 0.0 and out < max_w else [0.0, true]

			if not bool(wr[1]) and why == "":
				why = "steep"

			var w: Array = _want(box, level_y, at, g, wr, keep_m, cfg)
			cells[Vector2i(i, j)] = [at.x, at.y, g, float(w[0]) if not w.is_empty() else g, not w.is_empty()]

			if not w.is_empty():
				spots.append([at.x, at.y, float(w[0]), float(w[1])])

	if why == "":
		for key in cells:
			var c0: Array = cells[key]

			for nb in [Vector2i(1, 0), Vector2i(0, 1)]:
				var c1: Variant = cells.get(key + nb)

				if c1 == null or not (bool(c0[4]) or bool(c1[4])):
					continue

				var step: float = absf(float(c1[3]) - float(c0[3]))

				if step > slope + SLACK_M and step > absf(float(c1[2]) - float(c0[2])) + 0.05:   # SLACK_M: a cell left within it of its target
					why = "steep"   # the plan made a step steeper than an easy walk, where the ground had none
					break

			if why != "":
				break

	return {"ok": why == "", "why": why, "spots": spots}

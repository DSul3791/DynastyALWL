extends RefCounted

const TreeBuilder := preload("res://src/flora/tree_builder.gd")
const TreeTrunks := preload("res://src/flora/tree_trunks.gd")

# Where a felled trunk comes to rest (Kathleen, Dave's tree-fall job). The trunk hinges at the stump and its axis is one straight line from the hinge,
# so on any ground it rests on the highest point it meets: the pose is the lowest pitch (radians above the horizontal, negative = running downhill)
# at which the trunk, thinning from its butt radius to 55 percent at the top, stays on or above the ground sampled along it. It never sinks into a rising
# slope, and it follows a falling one. `choose` tries the fall away from the player first, then swings it up to 80 degrees either side, and takes the first
# direction that does not have to climb steeply; with none, the gentlest one.

const MAX_RISE := 0.45                                   # radians (26 degrees): a trunk climbing more than this tries another direction
const MAX_DOWN := 1.0                                    # radians: a trunk is never laid steeper than this downhill (the far end then hangs a little over a dip)
const STEP_M := 0.75                                     # ground sample spacing along the trunk
const SWINGS := [0.0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.4, -1.4]   # radians off the away direction, nearest first


# The resting pitch for a trunk hinged at `base` (the foot of the stump on the ground) falling along `yaw` (0 = +Z, as the trunk record), or 0 when the ground is unknown.
static func pitch_for(base: Vector3, yaw: float, length: float, radius: float, ground: Callable) -> float:
	var dir: Vector2 = Vector2(sin(yaw), cos(yaw))
	var pitch: float = 0.0

	for pass_no in 2:   # the second pass samples the horizontal reach the first pose leaves
		var reach: float = length * cos(pitch) if pass_no > 0 else length
		var best: float = -INF
		var steps: int = maxi(1, int(ceil(reach / STEP_M)))

		for k in range(1, steps + 1):
			var d: float = minf(float(k) * STEP_M, reach)
			var g: float = float(ground.call(base.x + dir.x * d, base.z + dir.y * d))

			if is_nan(g):
				continue

			var r: float = radius * (1.0 - 0.45 * d / maxf(length, 0.5))
			best = maxf(best, atan2((g + r) - (base.y + radius), d))

		pitch = clampf(best if best > -INF else 0.0, -MAX_DOWN, 1.3)

		if pitch > MAX_RISE:   # too steep a climb to refine: the caller tries another direction (a refined, nearly upright reach would skip the rising ground that made it steep)
			return pitch

	return pitch


# The way a felled tree goes (QA #105, Dave 9 Dec 2026: "keep pointing the way you want it to fall and cutting. the lower your skill the higher
# the chance of it falling in any random direction and the higher your skill the better chance there is of it falling exactly where you are aiming",
# with the wind's direction and strength in play). `away`: the aim, from the feller to the tree; `skill` 0 (a new hand) to 1 (a master); `wind` 0..1 and
# `wind_dir` (the way it blows toward, as Weather: (cos, sin) on (x, z)); cfg: drops.json felling "aim". The same length as `away`.
static func aim(away: Vector2, skill: float, wind: float, wind_dir: float, cfg: Dictionary, rng: RandomNumberGenerator) -> Vector2:
	if away.length() < 0.01:
		return away

	var clumsy: float = 1.0 - clampf(skill, 0.0, 1.0)
	var off: float = rng.randf_range(-PI, PI) if rng.randf() < float(cfg.get("any_way_chance", 0.5)) * clumsy \
		else rng.randf_range(-1.0, 1.0) * deg_to_rad(float(cfg.get("miss_deg", 30.0))) * clumsy
	var dir: Vector2 = away.rotated(off)
	var pull: float = clampf(wind, 0.0, 1.0) * float(cfg.get("wind_pull", 0.5)) * (1.0 - 0.5 * (1.0 - clumsy))   # a master allows for half the wind
	return dir.rotated(angle_difference(dir.angle(), wind_dir) * pull)


# {"yaw": the fall direction, "pitch": the resting pitch} for a tree of this length and butt radius at `base`; `away` is the horizontal direction from the player to the tree.
static func choose(base: Vector3, away: Vector2, length: float, radius: float, ground: Callable) -> Dictionary:
	var yaw0: float = atan2(away.x, away.y) if away.length() > 0.01 else 0.0
	var best_yaw: float = yaw0
	var best_pitch: float = INF

	for swing in SWINGS:
		var yaw: float = yaw0 + float(swing)
		var pitch: float = pitch_for(base, yaw, length, radius, ground)

		if pitch <= MAX_RISE:
			return {"yaw": yaw, "pitch": pitch}

		if pitch < best_pitch:
			best_pitch = pitch
			best_yaw = yaw

	return {"yaw": best_yaw, "pitch": best_pitch}


# The butt radius a standing tree is drawn with (flora_view scales one model, built at the species' reference height, by height / reference, and
# tree_builder never thins a broadleaf trunk below 3.5 percent of the height it is built at). A felled trunk and its stump use the same radius, so the
# tree does not change size when it falls (Dave 2 Nov, bug 11). With no reference height known the species' own trunk is used as before.
static func standing_radius(trunk_m: float, ref_height: float, height: float, broadleaf: bool) -> float:
	var base: float = maxf(trunk_m, ref_height * 0.035) if broadleaf else trunk_m

	if ref_height <= 0.0 or height <= 0.0:
		return base

	return base * height / ref_height


# The model variant flora_view.gd draws for the tree `id` (tree_trunks.gd drawn_variant, which the client pack has; this script is server only).
static func drawn_variant(entry: Dictionary, id: int, height: float) -> int:
	return TreeTrunks.drawn_variant(entry, id, height)


# The butt radius the client draws this standing tree with: its model's trunk (tree_builder.gd trunk_radius) at the reference height the model is
# built at, scaled by height / reference like flora_view. A young beech is a slim pole, so it falls as one (Dave 2 Nov, skinny tree, big stump).
static func drawn_radius(entry: Dictionary, id: int, height: float) -> float:
	var span: Array = entry.get("height_m", [])
	var ref_height: float = 0.5 * (float(span[0]) + float(span[1])) if span.size() >= 2 else 0.0

	if ref_height <= 0.0 or height <= 0.0:
		return maxf(float(entry.get("trunk_m", 0.4)), 0.03)

	return TreeBuilder.trunk_radius(entry, ref_height, drawn_variant(entry, id, height)) * height / ref_height

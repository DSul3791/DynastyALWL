extends RefCounted

# Smoke fills a closed room (QA #172, TINY; Dave 17 Dec 2026: "smoke recongnizing walls and roofs should be a thing. it should work the same as
# valheim where you need to leave it a space to get out or build a chimney"). A lit campfire under a built roof traces its
# room: RAYS level lines go out from the fire up to REACH_M, each stopping at the first wall of the fire's storey (a wall piece whose height
# overlaps BAND_LOW_M..BAND_HIGH_M above the fire). The smoke gets out through:
#   - "side": a line that meets no wall (a gap in the walls, or a room wider than REACH_M);
#   - "window": a window on the wall line a line meets, or a doorway with no closed door in it (the caller marks those rows open);
#   - "roof": a spot inside the walls, on a line, with no built roof over it (a gap in the roof: a smoke hole).
# With none of these the room is closed and fills in FILL_S; with one it clears in CLEAR_S. The Fireplace has its own chimney and never fills a
# room (it is no campfire). Pure functions on plain rows, so server_items and a test share them. Numbers are the thread's picks, open to Dave.

const RAYS := 16
const REACH_M := 10.0
const BAND_LOW_M := 0.3              # a wall counts when it reaches above the fire's base plus this...
const BAND_HIGH_M := 3.9             # ...and its foot is below the fire's base plus this (one 4 m storey)
const WALL_EDGE_M := 0.15            # a line passing this close past a wall's end still meets it (the joint between two walls)
const LINE_M := 0.3                  # pieces this much further along the line than the first wall met stand on the same wall line (stacked)
const ROOF_SAMPLES_M := [1.0, 2.5, 4.0, 6.0, 8.0]   # spots on each line, inside the walls, whose roof is checked
const CHECK_S := 2.0                 # the server traces a fire's room this often
const FILL_S := 120.0                # a closed room goes from clear to full in this long
const CLEAR_S := 30.0                # an open one from full to clear
const WARN_AT := 0.5                 # from this full the player is told (text and the inner voice)
const HARM_AT := 0.85                # from this full the smoke hurts
const HARM_HP := 3.0                 # health lost a hit...
const HARM_EVERY_S := 3.0            # ...one hit this often; never below 1 health
const SHOWN_STEPS := 4               # the level the client is sent: 0 clear .. 4 full


# A wall row from a placed wall piece: [x, z, yaw degrees, half width, foot y, top y, open]. open: a window, or a doorway with no closed door.
static func wall_row(pos: Vector3, yaw_deg: float, width_m: float, height_m: float, open: bool) -> Array:
	return [pos.x, pos.z, yaw_deg, width_m * 0.5, pos.y, pos.y + height_m, open]


# How far along the level line from `from` in `dir` (a unit Vector2 in x, z) it meets the wall row, INF when it misses. The wall runs along the
# piece's own x axis turned by its yaw (Basis(Vector3.UP, yaw) * Vector3.RIGHT = (cos, 0, -sin)).
static func hit_m(from: Vector2, dir: Vector2, row: Array) -> float:
	var yaw: float = deg_to_rad(float(row[2]))
	var along: Vector2 = Vector2(cos(yaw), -sin(yaw))
	var den: float = dir.x * along.y - dir.y * along.x

	if absf(den) < 1.0e-6:
		return INF   # the line runs along the wall

	var d: Vector2 = Vector2(float(row[0]), float(row[1])) - from
	var t: float = (d.x * along.y - d.y * along.x) / den
	var s: float = (d.x * dir.y - d.y * dir.x) / den

	if t <= 0.0 or absf(s) > float(row[3]) + WALL_EDGE_M:
		return INF

	return t


# Whether the wall row stands in the fire's storey.
static func in_band(fire: Vector3, row: Array) -> bool:
	return float(row[5]) > fire.y + BAND_LOW_M and float(row[4]) < fire.y + BAND_HIGH_M


# How the smoke gets out of the fire's room: "side", "window", "roof", or "" when the room is closed. `roofed`: Callable(Vector3) -> bool, a
# built roof over that spot.
static func vent(fire: Vector3, rows: Array, roofed: Callable) -> String:
	var from: Vector2 = Vector2(fire.x, fire.z)
	var band: Array = rows.filter(func(r): return in_band(fire, r))

	for k in RAYS:
		var a: float = TAU * float(k) / float(RAYS)
		var dir: Vector2 = Vector2(cos(a), sin(a))
		var best: float = REACH_M
		var met: Array = []   # [distance, row] for every wall the line meets

		for row in band:
			var t: float = hit_m(from, dir, row)

			if t < REACH_M:
				met.append([t, row])
				best = minf(best, t)

		if met.is_empty():
			return "side"

		for pair in met:
			if float(pair[0]) <= best + LINE_M and bool(pair[1][6]):
				return "window"

		for d in ROOF_SAMPLES_M:
			if float(d) < best - 0.3 and not bool(roofed.call(Vector3(fire.x + dir.x * float(d), fire.y + 1.0, fire.z + dir.y * float(d)))):
				return "roof"

	return ""


# Whether walls stand all round a spot (QA #176, Dave 18 Dec 2026, R-SURV-SHELTER-WARMTH): every level line from it meets a wall of its storey
# within REACH_M. A window or a doorway is still a wall here (it is the "or equivalent" of four walls); a wall piece left out is a gap.
static func walled(spot: Vector3, rows: Array) -> bool:
	var from: Vector2 = Vector2(spot.x, spot.z)
	var band: Array = rows.filter(func(r): return in_band(spot, r))

	for k in RAYS:
		var a: float = TAU * float(k) / float(RAYS)
		var dir: Vector2 = Vector2(cos(a), sin(a))

		if not band.any(func(r): return hit_m(from, dir, r) < REACH_M):
			return false

	return true


# Whether a spot is in the fire's room: within REACH_M across the ground, in its storey, and no wall between the fire and it.
static func inside(fire: Vector3, spot: Vector3, rows: Array) -> bool:
	var across: Vector2 = Vector2(spot.x - fire.x, spot.z - fire.z)
	var far: float = across.length()

	if far > REACH_M or spot.y < fire.y - 1.0 or spot.y > fire.y + BAND_HIGH_M:
		return false

	if far < 0.05:
		return true

	var dir: Vector2 = across / far

	for row in rows:
		if in_band(fire, row) and hit_m(Vector2(fire.x, fire.z), dir, row) < far - 0.05:
			return false

	return true


# The room's smoke after `dt` seconds, 0 clear .. 1 full: it fills while the room is closed and the fire burns, else it clears.
static func step(level: float, filling: bool, dt: float) -> float:
	if filling:
		return minf(level + dt / FILL_S, 1.0)

	return maxf(level - dt / CLEAR_S, 0.0)


# The step the client is sent (a row is sent again only when this changes).
static func shown(level: float) -> int:
	return int(floor(clampf(level, 0.0, 1.0) * float(SHOWN_STEPS) + 0.001))

extends RefCounted

# Swimming (River start thread, job 1 of the water refill, 2026-10-21). Pure rules shared by the
# client controller (which moves the player) and the server (which decides the exertion cost from
# where a player is, so a client cannot opt out of it). The player is a 1.8 m capsule whose
# origin is its centre; there is no real water volume in the physics, so the water is a surface
# level over the ground (WaterVolume) and swimming is a state the controller enters from it.

const WaterVolume := preload("res://src/shared/water_volume.gd")

const BODY_HEIGHT_M := 1.8
const SWIM_DEPTH_M := 1.0        # water this deep over the ground: swimming, not wading (data/movement.json swim_depth_m wins; QA #32 was 1.3)
const FEET_UNDER_M := 0.6        # feet at least this far under the surface: in the water (standing on ice at the surface is not)
const HEAD_ABOVE_M := 0.45       # floating, the top of the head rides this far above the surface: the eyes (EYE_ABOVE_CENTRE_M) 0.25 m clear, so the view is out of the water (Dave 6 Dec 2026, R-PLAYER-SWIM-REST; was 0.25, eyes 5 cm up and under with every ripple)
const RISE_NEAR_M := 0.6         # a swimmer this close under the float line, with no dive key, floats up to it (a swell or a last stroke never leaves the head just under)
const RISE_SPEED := 0.5          # m/s that float up
const SINK_SPEED := 0.9          # m/s the body settles down to the float line (walking into deep water: sink, head out)
const WALK_SPEED := 2.0          # m/s swimming (movement.json swim.pace_mps by the Swimming skill wins)
const FAST_SPEED := 3.0          # m/s swimming hard (Shift): costs more (movement.json swim.fast_mps wins)
const VERTICAL_SPEED := 2.2      # m/s up (Space) or down (Ctrl)
const VERTICAL_ACCEL := 6.0      # m/s2 the vertical speed follows its wish
const MOVEMENT_PATH := "res://data/movement.json"
static var _movement: Dictionary = {}
const CLIMB_REACH_M := 0.75      # how far ahead a bank or floe edge is looked for when climbing out
const CLIMB_MAX_M := 1.15        # a ledge up to this far above the water can be climbed onto
const CLIMB_SPEED := 5.0         # m/s upward in the pull-out


# Swimming: deep water over the ground and the feet well under the surface.
static func swimming(centre_y: float, surface: float, ground: float) -> bool:
	if is_nan(surface):
		return false

	var feet: float = centre_y - BODY_HEIGHT_M * 0.5
	return WaterVolume.depth(surface, ground) >= swim_depth() and feet < surface - FEET_UNDER_M


# How deep the water stands over the feet of a body centred at centre_y (0 on land, on ice at the surface, or in a tunnel under the bed):
# wading wets the clothes.
static func wade_m(centre_y: float, surface: float, ground: float) -> float:
	var feet: float = centre_y - BODY_HEIGHT_M * 0.5
	return 0.0 if is_nan(surface) or feet < ground - 0.5 else maxf(surface - feet, 0.0)


# data/movement.json, read once.
static func movement() -> Dictionary:
	if _movement.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MOVEMENT_PATH)) if FileAccess.file_exists(MOVEMENT_PATH) else null
		_movement = parsed if parsed is Dictionary else {"none": true}

	return _movement


# The water over the bed that floats a player (movement.json swim_depth_m).
static func swim_depth() -> float:
	return float(movement().get("swim_depth_m", SWIM_DEPTH_M))


# Breath (Dave 2026-10-21): the air runs down only with the eyes under water. The eye sits this far
# above the capsule's centre, and the water must be this deep over the ground (so lying in a shallow
# ford does not count).
const EYE_ABOVE_CENTRE_M := 0.7
const HEAD_UNDER_DEPTH_M := 1.0


# Head under water: the eyes below the surface of water deep enough to dive in.
static func head_under(centre_y: float, surface: float, ground: float) -> bool:
	if is_nan(surface):
		return false

	return WaterVolume.depth(surface, ground) >= HEAD_UNDER_DEPTH_M and centre_y + EYE_ABOVE_CENTRE_M < surface


# How fast the air runs down against the one-per-second pace of ordinary swimming: slower resting
# or floating still, faster swimming hard. `speed` is the swimmer's speed in m/s.
static func breath_drain(speed: float, rest_speed: float, rest_mult: float, hard_speed: float, hard_mult: float) -> float:
	if speed <= rest_speed:
		return rest_mult

	if speed >= hard_speed:
		return hard_mult

	return 1.0


# The water a body at height `y` has under it, sea included: {surface, ground} or {} when dry.
# `surface` is the grid's inland level (NAN where there is none), `ground` the seabed or bed below (NAN when
# no collider was found). Ground below sea level (0 m) is under the sea whatever the grid says: a river-mouth
# or sim level at or under 0 m, or a missing grid cell, must not turn the sea into dry land (Dave 2 Nov 2026:
# walking the ocean floor with footstep sounds instead of swimming). With no ground found below sea level the
# body is over open deep sea, so the bed is taken as far down.
const DEEP_SEA_BED_M := -1000.0


static func water_at(y: float, surface: float, ground: float, sea: float = 0.0) -> Dictionary:
	# `sea` is the sea surface here (M5: the swell's height, ocean_waves.gd height(), on the client; 0 m where nobody passes it). Whether
	# ground is under the sea is still decided at the still level, 0 m, so a passing crest does not flood a beach.
	if is_nan(ground):
		if is_nan(surface):
			if y >= maxf(sea, 0.0):
				return {}

			surface = sea
			ground = DEEP_SEA_BED_M
		elif surface < 0.0 and y < 0.0:
			surface = sea
			ground = DEEP_SEA_BED_M
	elif ground < 0.0 and (is_nan(surface) or surface < 0.0):
		surface = sea

	if is_nan(surface):
		return {}

	return {"surface": surface, "ground": ground}


# Where the capsule's centre sits floating at the surface.
static func float_centre(surface: float) -> float:
	return surface + HEAD_ABOVE_M - BODY_HEIGHT_M * 0.5


# Wading: the feet in the water, not standing on ice or a floe at its surface (whose bed the wade depth still reads).
static func wading(centre_y: float, surface: float) -> bool:
	return not is_nan(surface) and centre_y - BODY_HEIGHT_M * 0.5 < surface - 0.05


# The most a wader moves, m/s, through water `depth` m deep over the bed (movement.json wade_cap; QA #32): no limit above the first
# row's depth, straight lines between rows, the last row's speed past it.
static func wade_cap(depth: float) -> float:
	var rows: Array = movement().get("wade_cap", [])

	if rows.is_empty() or depth < float(rows[0][0]):
		return INF

	for i in range(1, rows.size()):
		if depth < float(rows[i][0]):
			var t: float = (depth - float(rows[i - 1][0])) / maxf(float(rows[i][0]) - float(rows[i - 1][0]), 0.001)
			return lerpf(float(rows[i - 1][1]), float(rows[i][1]), t)

	return float(rows[-1][1])


# The vertical speed while swimming: neutral buoyancy. A body above the float line sinks gently to
# it (head out of the water); a body below it stays where it is (no drifting up after a dive).
# Space swims up, Ctrl dives, and the speed eases there instead of jumping.
static func vertical_speed(centre_y: float, surface: float, current: float, up: bool, down: bool, delta: float, stroke_vy: float = 0.0) -> float:
	var wish: float = 0.0
	var above: float = centre_y - float_centre(surface)

	if above > 0.0:
		wish = -minf(SINK_SPEED, above * 3.0)
	elif above > -RISE_NEAR_M:
		wish = minf(RISE_SPEED, -above * 3.0)   # just under the line: float up to it, head and eyes out

	# BUG-028: swimming forward follows the camera pitch (look up to rise, look down to dive); never above the float line.
	if stroke_vy > 0.0 and above < 0.0:
		wish = minf(stroke_vy, -above * 3.0)
	elif stroke_vy < 0.0:
		wish = stroke_vy

	if up:
		wish = VERTICAL_SPEED
	elif down:
		wish = -VERTICAL_SPEED

	return move_toward(current, wish, VERTICAL_ACCEL * delta)


# The vertical speed (m/s, up positive) a swimmer's strokes give from the camera pitch (radians, up positive) and the forward
# input (+1 W, -1 S, 0 none): the stroke speed times the sine of the pitch, so looking straight up swims straight up.
# A small dead zone (about 5 degrees) keeps a level swim level.
static func pitch_wish(pitch: float, forward: float, stroke: float) -> float:
	if forward == 0.0 or absf(pitch) < deg_to_rad(5.0):
		return 0.0

	return clampf(sin(pitch) * forward * stroke, -VERTICAL_SPEED, VERTICAL_SPEED)


# movement.json "swim" (Dave 6 Dec 2026, R-PLAYER-SWIM-REST): pace by skill, effort and the calm-water line.
static func cfg() -> Dictionary:
	return movement().get("swim", {})


# The most pace a swimmer has (fast = Shift held), m/s, at Swimming skill `skill` (1 to 100): unskilled at the low end of movement.json
# swim.pace_mps / fast_mps, a master at the high end, straight between.
static func pace(fast: bool, skill: float = 1.0) -> float:
	var row: Array = cfg().get("fast_mps" if fast else "pace_mps", [FAST_SPEED, FAST_SPEED] if fast else [WALK_SPEED, WALK_SPEED])
	return lerpf(float(row[0]), float(row[1]), clampf((skill - 1.0) / 99.0, 0.0, 1.0))


# Effort (the server's exertion scale: standing 0, walking 0.4, rest line 0.52, running 1) a swimmer puts in at `speed` m/s with
# Swimming skill `skill`, in waves of size `waves` (weather.gd wave_size, 0 everyday swell to 1 storm). Floating or treading in calm water is rest, like standing on land; a normal stroke
# is walking work (swim.normal_effort, under the rest line, so it is kept up all day); Shift climbs to swim.fast_effort. Waves above
# swim.calm_waves add a little (swim.wave_effort_per_unit times the excess, at most swim.wave_effort_max), treading water or not.
static func effort(speed: float, skill: float = 1.0, waves: float = 0.0) -> float:
	var c: Dictionary = cfg()
	var normal: float = pace(false, skill)
	var fast: float = maxf(pace(true, skill), normal + 0.01)
	var normal_effort: float = float(c.get("normal_effort", 0.4))
	var stroke: float = 0.0

	if speed > float(c.get("float_mps", 0.3)):
		stroke = normal_effort * minf(speed / normal, 1.0) if speed <= normal else lerpf(normal_effort, float(c.get("fast_effort", 0.9)), clampf((speed - normal) / (fast - normal), 0.0, 1.0))

	var rough: float = clampf((waves - float(c.get("calm_waves", 0.2))) * float(c.get("wave_effort_per_unit", 0.8)), 0.0, float(c.get("wave_effort_max", 0.7)))
	return minf(stroke + rough, 1.1)   # hard in a storm is no more than a sprint (fitness max_effort)

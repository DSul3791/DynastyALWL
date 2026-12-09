extends RefCounted

# Where the body is set down when the ground under it first has collision: at a join, after a death and after a rescue (passed out in the
# water or the cold, or carried out of rock), terrain_client._arrive_on_ground.
#
# QA #44 (TINY, build 12155, 5 Dec 2026): after passing out in the water the player woke at the camp under the ground, bouncing up and down
# through it and hurt down to 11 health. The set-down put the body's position 0.5 m over the ground, but that position is the MIDDLE of the
# 1.8 m capsule (the feet are BODY_HALF_M under it in every stance, stance.gd apply_shape), so the feet were 0.4 m inside the ground. Standing,
# the capsule was pushed back up; lying (a rescued player wakes lying, R-CORE-PASS-OUT) the small lying shape's middle was under the ground's
# surface, and the one-sided ground collision let it drop through. Under the ground the client's rescue stood it back on top, the next set-down
# put it into the ground again, and so on. Now the feet are set FEET_CLEAR_M over the floor, from above or from below.

const BODY_HALF_M := 0.9        # the body's position is the middle of its 1.8 m capsule; the feet are this far under it in every stance
const FEET_CLEAR_M := 0.05      # the feet are set this far over the floor (no fall, nothing in the ground)
const HIGH_SLACK_M := 0.2       # a body this little over the set-down height is left where it is (it settles by itself, no visible move)
const ROOF_OVER_FEET_M := 0.4  # a first floor this far over the feet may be a low roof (QA #95): a floor found under it, near the feet, wins
const FLOOR_UNDER_FEET_M := 1.0 # ... at most this far under the feet
const RAY_UP_M := 0.5           # the floor is looked for from this far over the body's middle (still under its head: not the roof of a tunnel)
const RESPAWN_HOLE_M := 6.0     # after a respawn or rescue, a first floor more than this under the server's spot is not the ground yet
const RESUME_HOLE_M := 2.0      # QA #95: at a join back at the spot left, a first floor more than this under it is ground still loading (a trail's
                                # fill on a mountainside: set down on the bare slope under it, TINY slid off and died)
const RESPAWN_WAIT_MS := 20000  # ... waited for at most this long (then the floor there is taken, as before)


# The body's height to set it down at over `floor_y` (the first floor under the body), or NAN to leave it where it is. Water has no collider:
# over water the body arrives at its surface (`water_surface`, NAN for none), swimming, never on the bed.
static func set_down_y(body_y: float, floor_y: float, water_surface: float = NAN) -> float:
	if is_nan(floor_y):
		return NAN

	var target: float = floor_y + BODY_HALF_M + FEET_CLEAR_M

	if not is_nan(water_surface):
		target = maxf(target, water_surface)

	if body_y > target + HIGH_SLACK_M or body_y < target:
		return target

	return NAN


# True when a floor found under a respawn or rescue spot can be the ground there: not a cave's floor or a block still loading far under the
# spot (the server sets the spot about 2 m over the ground, server_items.dug_out_height). `spot_y` NAN: no spot to judge by, any floor will do.
static func respawn_floor_ok(floor_y: float, spot_y: float, hole_m: float = RESPAWN_HOLE_M) -> bool:
	return is_nan(spot_y) or (not is_nan(floor_y) and floor_y >= spot_y - hole_m)


# The first floor under the middle of `body` (it is left out), looked for from RAY_UP_M over it: only faces turned up are floors (a tunnel's
# roof seen from inside the rock is not), NAN when there is none within `depth_m`.
static func floor_below(body: CollisionObject3D, depth_m: float = 200.0, feet_y: float = NAN) -> float:
	var p: Vector3 = body.global_position
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p + Vector3(0.0, RAY_UP_M, 0.0), p + Vector3(0.0, -depth_m, 0.0))
	query.exclude = [body.get_rid()]
	query.collision_mask = body.collision_mask   # what the body stands on, nothing it passes through
	query.hit_back_faces = false
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(query)

	if hit.is_empty():
		return NAN

	# QA #95 (TINY, 12708: logged out under a lean-to, came back on top of it): a roof lower than RAY_UP_M over the body's middle (a lean-to's
	# low side, a bed's canopy) was taken for the floor. Something well over the feet with a floor just under them is a roof: the floor is that.
	var first: float = float(hit["position"].y)
	var feet: float = feet_y if not is_nan(feet_y) else p.y - BODY_HALF_M   # a resume waits 1 m over its spot: its feet are the spot's (terrain_client _on_start_at)

	if first > feet + ROOF_OVER_FEET_M:
		query.from = Vector3(p.x, first - 0.05, p.z)
		var under: Dictionary = space.intersect_ray(query)

		if not under.is_empty() and float(under["position"].y) >= feet - FLOOR_UNDER_FEET_M:
			return float(under["position"].y)

	return first

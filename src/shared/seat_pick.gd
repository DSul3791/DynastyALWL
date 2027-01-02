extends RefCounted
# Which spot of a seat a sitter takes (Dave 2 Jan 2027: "Maximum two people per bench. when you sit on one you take either the left or the
# right side. start with the left side."). A seat has its structures.json sit_spots_x (a Log - Bench two); a spot is taken when another
# sitter (player or NPC) is within TAKEN_M of it. Used by the client (terrain_client.gd _sit_on_seat) and the server (server_items.gd
# _set_stance: two players pressing E at the same moment). design/FIRE_BENCHES_PLAN.md.

const TAKEN_M := 0.3   # half the 0.6 m between a Log - Bench's two spots


# The spots in order from the sitter's left. facing_z: the way the sitter faces along the seat's own Z (+1 or -1). A body facing local +Z
# has its left hand at local +X (Vector3.UP.cross(Vector3(0, 0, 1)) = +X), so the left spot is the one with the largest x * facing_z.
static func left_first(spots: Array, facing_z: float) -> Array:
	var out: Array = spots.duplicate()
	out.sort_custom(func(p, q): return float(p) * facing_z > float(q) * facing_z)
	return out


# True when one of `others` (world positions) is within TAKEN_M of `at`, across the ground.
static func taken(at: Vector3, others: Array) -> bool:
	for p in others:
		if p is Vector3 and Vector2((p as Vector3).x - at.x, (p as Vector3).z - at.z).length() < TAKEN_M:
			return true

	return false


# The x of the first free spot from the sitter's left, or null when every spot is taken (the seat is full).
static func free_spot(seat_pos: Vector3, turn: Basis, spots: Array, facing_z: float, others: Array) -> Variant:
	for x in left_first(spots, facing_z):
		if not taken(seat_pos + turn * Vector3(float(x), 0.0, 0.0), others):
			return float(x)

	return null

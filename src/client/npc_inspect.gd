extends RefCounted
# Inspect mode on a person (the healer's rounds slice 2, /mnt/project-files/design/HEALER_PLAN.md): their name, and while sick
# "(sick: fever)"; from Cooking 24 also the cure ("Cure: Willow bark tea"). The sick tag comes in the NPC roster (row 8, "tag|cures",
# server_npcs.gd roster from town_healer.gd sync_tags); npc_view.gd keeps it as roster[id]["sick"].

const BODY_M := 0.45          # a person counts as looked at when the look ray passes this near their upright line
const TALL_M := 1.9           # from the feet to the top of the head
const CURE_COOKING := 24.0    # healer.json inspect_cure_cooking: from this Cooking, Inspect names the cure


# The id of the person the look ray passes through within reach_m (flat from `from`), "" for none: the ray must pass within BODY_M of the
# body's upright line between the feet and the top of the head, nearest first, and no wall or ground may stand between (one physics ray
# from the player's head, so a third-person camera behind the player is not blocked by the player).
static func aimed(view: Node3D, eye: Vector3, forward: Vector3, from: Vector3, reach_m: float, skip: Array = []) -> String:
	if view == null:
		return ""

	var bodies: Dictionary = view.get("_bodies")
	var best: String = ""
	var best_along: float = INF

	for id in bodies:
		var feet: Vector3 = bodies[id]["target"]

		if Vector2(feet.x - from.x, feet.z - from.z).length() > reach_m:
			continue

		var along: float = ray_hits(eye, forward, feet)

		if along < 0.0 or along >= best_along or _blocked(view, from + Vector3(0.0, 1.5, 0.0), feet + Vector3(0.0, 1.2, 0.0), skip):
			continue

		best_along = along
		best = str(id)

	return best


# How far along the look ray it passes through a person standing at `feet`, or -1 when it misses them.
static func ray_hits(eye: Vector3, forward: Vector3, feet: Vector3) -> float:
	var dir: Vector3 = forward.normalized()
	var flat: Vector2 = Vector2(dir.x, dir.z)
	var to: Vector2 = Vector2(feet.x - eye.x, feet.z - eye.z)
	var t: float = to.dot(flat) / maxf(flat.length_squared(), 1.0e-6)   # where the ray comes nearest the body's upright line, seen from above

	if t <= 0.0 or (to - flat * t).length() > BODY_M:
		return -1.0

	var y: float = eye.y + dir.y * t

	if y < feet.y or y > feet.y + TALL_M:
		return -1.0

	return t * flat.length()


static func _blocked(view: Node3D, a: Vector3, b: Vector3, skip: Array) -> bool:
	if not view.is_inside_tree():
		return false

	var query := PhysicsRayQueryParameters3D.create(a, b)
	query.exclude = skip
	return not view.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# What Inspect shows on person `id`, for a player with Cooking `cooking`.
static func text(view: Node3D, id: String, cooking: float) -> String:
	var row: Dictionary = (view.get("roster") as Dictionary).get(id, {})
	return line(str(row.get("name", id)), str(row.get("sick", "")), cooking)


static func line(name: String, sick: String, cooking: float) -> String:
	if sick == "":
		return name

	var parts: PackedStringArray = sick.split("|")
	var out: String = "%s\n(sick: %s)" % [name, parts[0]]

	if cooking >= CURE_COOKING and parts.size() > 1 and parts[1] != "":
		out += "\nCure: %s" % parts[1]

	return out

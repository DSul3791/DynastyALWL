extends RefCounted
# Inspect mode on a person (the healer's rounds slice 2, /mnt/project-files/design/HEALER_PLAN.md): their name, and while sick
# "(sick: fever)"; from Cooking 24 also the cure ("Cure: Willow bark tea"). The sick tag comes in the NPC roster (row 8, "tag|cures",
# server_npcs.gd roster from town_healer.gd sync_tags); npc_view.gd keeps it as roster[id]["sick"].

const PICK_DEG := 12.0        # how far off the middle of the screen a person still counts as looked at (tame_tags.gd uses the same idea)
const CURE_COOKING := 24.0    # healer.json inspect_cure_cooking: from this Cooking, Inspect names the cure


# The id of the person nearest the middle of the screen within reach_m (flat from `from`), "" for none.
static func aimed(view: Node, eye: Vector3, forward: Vector3, from: Vector3, reach_m: float) -> String:
	if view == null:
		return ""

	var best: String = ""
	var best_cos: float = cos(deg_to_rad(PICK_DEG))

	var bodies: Dictionary = view.get("_bodies")

	for id in bodies:
		var p: Vector3 = bodies[id]["target"]

		if Vector2(p.x - from.x, p.z - from.z).length() > reach_m:
			continue

		var c: float = forward.normalized().dot((p + Vector3(0.0, 1.0, 0.0) - eye).normalized())

		if c > best_cos:
			best_cos = c
			best = str(id)

	return best


# What Inspect shows on person `id`, for a player with Cooking `cooking`.
static func text(view: Node, id: String, cooking: float) -> String:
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

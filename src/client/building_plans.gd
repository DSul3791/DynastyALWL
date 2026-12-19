extends RefCounted

# Saved building plans for the hammer (Dave 3 Nov 2026): "Save building plan" in the hammer menu keeps a whole standing structure (every
# piece the hammer can place from a blueprint that touches the one you aimed at) and the plan joins the menu, so the whole structure can be
# placed again. A plan is relative to its lowest piece, so it can be turned and set down anywhere. Kept in user://building_plans.json on
# this computer. The pure parts (capture, placements, cost) take plain rows so a test can run them without a screen.
#
#   plan = {"name": String, "pieces": [{"bp": blueprint number, "dx": float, "dy": float, "dz": float, "yaw": float degrees}, ...]}
#   piece 0 is the anchor (dx = dy = dz = 0): the ghost shows it, and the rest follow it. The anchor may carry "lift": the mouse wheel steps
#   (PlacementRules.LIFT_STEP_M) its foundation stands above the ground, so a raised building places raised; capture does not record it (it does not know the ground).

const PlacementRules := preload("res://src/shared/placement_rules.gd")

const PATH := "user://building_plans.json"
const LINK_M := 6.0          # pieces closer than this to a member belong to the same structure (a wall is about 4 m wide)
const MAX_PIECES := 160
const SEED_REACH_M := 4.5    # the piece nearest the aim must be this close
const MAX_PLANS := 40
const FILE_VERSION := 3      # 2: Roof 65 rises 1.0 m a row (26.565 degrees); a version 1 plan is taken to be saved at 25 degrees (newWallPlan.md section 7 item 10). 3: the walls are 4 m, a plan of 2.4 m walls is lifted
const BLUEPRINTS_PATH := "res://data/items/blueprints.json"

var plans: Array = []


func load_file(path: String = PATH) -> void:
	plans = []

	if not FileAccess.file_exists(path):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

	if typeof(parsed) != TYPE_DICTIONARY:
		return

	for plan in parsed.get("plans", []):
		if typeof(plan) == TYPE_DICTIONARY and typeof(plan.get("pieces", null)) == TYPE_ARRAY and not (plan["pieces"] as Array).is_empty():
			plans.append({"name": str(plan.get("name", "Plan")), "pieces": plan["pieces"]})

	var version: int = int(parsed.get("version", 1))

	if version < FILE_VERSION:
		var cfg: Dictionary = PlacementRules.load_config()
		var state_of_bp: Dictionary = {}

		for row in (JSON.parse_string(FileAccess.get_file_as_string(BLUEPRINTS_PATH)) as Dictionary).get("blueprints", {}).values():
			state_of_bp[int(row["number"])] = int(cfg.get("structures", {}).get(str(row.get("structure", "")), {}).get("state", -1))

		var old_walls: Dictionary = PlacementRules.walls_were(cfg)   # a plan of an older version has its walls 2.4 m high

		for plan in plans:
			if version < 2:
				move_roof_65(plan, state_of_bp, old_walls, 25.0)

			lift_walls(plan, state_of_bp, cfg)

		save_file(path)   # the file is kept at the new version, so a plan is moved once


func save_file(path: String = PATH) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)

	if file == null:
		return false

	file.store_string(JSON.stringify({"version": FILE_VERSION, "plans": plans}))
	return true


# Roof 65 changed from `was_deg` degrees to 26.565 (rise exactly 1.0 m a row): moves the Roof 65 pieces of `plan` as the server moves them in a saved world
# (PlacementRules.reshaped_roof_shifts with the old slope), so each keeps the end it rests on and the pieces on it move with it. Without it a falling panel
# above row 1 is more than 0.05 m from its exact middle and comes back rising (roof_panel_spot). `state_of_bp`: blueprint number -> structure state.
# The plan's pieces are the rows (its own frame, turned as the anchor); the anchor stays at dy 0. Returns how many pieces moved.
static func move_roof_65(plan: Dictionary, state_of_bp: Dictionary, cfg: Dictionary, was_deg: float) -> int:
	var rows: Array = []

	for piece in plan["pieces"]:
		rows.append({"pos": Vector3(float(piece["dx"]), float(piece["dy"]), float(piece["dz"])), "state": int(state_of_bp.get(int(piece["bp"]), -1)), "yaw": float(piece["yaw"])})

	var shifts: Array = PlacementRules.reshaped_roof_shifts(PlacementRules.roof_65_was(cfg, was_deg), rows)
	var moved: int = 0

	for i in rows.size():
		var by: float = float(shifts[i]) - float(shifts[0])

		if absf(by) >= 0.001:
			plan["pieces"][i]["dy"] = snappedf(float(plan["pieces"][i]["dy"]) + by, 0.01)
			moved += 1

	return moved


# The 4 m wall update (newWallPlan.md section 7 items 3 and 10, version 3): moves the pieces of `plan` as the server moves them in a saved world. `cfg` is the live
# config; the lifts are worked out with the old heights (PlacementRules.walls_were, wall_lifts), so each piece keeps what it rests on. An old stair also moves 0.8 m toward
# its top. The anchor stays at 0, 0, 0: every piece moves by its own change less the anchor's. Returns how many pieces moved.
static func lift_walls(plan: Dictionary, state_of_bp: Dictionary, cfg: Dictionary) -> int:
	var rows: Array = []

	for piece in plan["pieces"]:
		rows.append({"pos": Vector3(float(piece["dx"]), float(piece["dy"]), float(piece["dz"])), "state": int(state_of_bp.get(int(piece["bp"]), -1)), "yaw": float(piece["yaw"])})

	var old_walls: Dictionary = PlacementRules.walls_were(cfg)
	var lifts: Array = PlacementRules.wall_lifts(old_walls, rows)["lifts"]
	var after: Array = []

	for i in rows.size():
		var to: Vector3 = (rows[i]["pos"] as Vector3) + Vector3(0.0, float(lifts[i]), 0.0)

		if PlacementRules.structure_of_state(cfg, int(rows[i]["state"])).has("footprint_z_was"):   # an old stair
			var flat: Vector2 = PlacementRules.world_of(rows[i], Vector2(0.0, -PlacementRules.WALLS_STAIR_SHIFT_M))
			to = Vector3(flat.x, to.y, flat.y)

		after.append(to)

	var moved: int = 0

	for i in rows.size():
		var by: Vector3 = (after[i] as Vector3) - (after[0] as Vector3) - (rows[i]["pos"] as Vector3)

		if by.length() >= 0.001:
			plan["pieces"][i]["dx"] = snappedf(float(plan["pieces"][i]["dx"]) + by.x, 0.01)
			plan["pieces"][i]["dy"] = snappedf(float(plan["pieces"][i]["dy"]) + by.y, 0.01)
			plan["pieces"][i]["dz"] = snappedf(float(plan["pieces"][i]["dz"]) + by.z, 0.01)
			moved += 1

	return moved


# Adds a captured plan under the next free "Plan N" name. Returns its index, or -1 when the list is full.
func add(plan: Dictionary) -> int:
	if plans.size() >= MAX_PLANS:
		return -1

	var number: int = plans.size() + 1

	while plans.any(func(p: Dictionary) -> bool: return str(p["name"]) == "Plan %d" % number):
		number += 1

	plan["name"] = "Plan %d" % number
	plans.append(plan)
	return plans.size() - 1


# rows: [{"pos": Vector3, "state": int, "yaw": degrees}] for every structure standing; bp_of_state: state number -> blueprint number for the
# structures a hammer can place. Returns {} when nothing placeable is near `near`, else {"plan": plan, "skipped": pieces of the building
# that no blueprint makes (kit pieces), they are left out}.
static func capture(rows: Array, bp_of_state: Dictionary, near: Vector3) -> Dictionary:
	var usable: Array = []
	var others: Array = []

	for row in rows:
		if bp_of_state.has(int(row["state"])):
			usable.append(row)
		else:
			others.append(row)

	var start: Dictionary = {}
	var best: float = SEED_REACH_M

	for row in usable:
		var d: float = (row["pos"] as Vector3).distance_to(near)

		if d <= best:
			best = d
			start = row

	if start.is_empty():
		return {}

	var members: Array = [start]
	var grew: bool = true

	while grew and members.size() < MAX_PIECES:
		grew = false

		for row in usable:
			if members.has(row) or members.size() >= MAX_PIECES:
				continue

			for member in members:
				if (member["pos"] as Vector3).distance_to(row["pos"]) <= LINK_M:
					members.append(row)
					grew = true
					break

	# The anchor is the lowest piece (a foundation), the nearest to the aim when level.
	var anchor: Dictionary = members[0]

	for row in members:
		var lower: bool = float(row["pos"].y) < float(anchor["pos"].y) - 0.05
		var level_nearer: bool = absf(float(row["pos"].y) - float(anchor["pos"].y)) <= 0.05 and (row["pos"] as Vector3).distance_to(near) < (anchor["pos"] as Vector3).distance_to(near)

		if lower or level_nearer:
			anchor = row

	var turn: float = -deg_to_rad(float(anchor["yaw"]))
	var pieces: Array = [{"bp": int(bp_of_state[int(anchor["state"])]), "dx": 0.0, "dy": 0.0, "dz": 0.0, "yaw": 0.0}]
	var rest: Array = []

	for row in members:
		if row == anchor:
			continue

		var local: Vector3 = ((row["pos"] as Vector3) - (anchor["pos"] as Vector3)).rotated(Vector3.UP, turn)
		rest.append({"bp": int(bp_of_state[int(row["state"])]), "dx": snappedf(local.x, 0.01), "dy": snappedf(local.y, 0.01), "dz": snappedf(local.z, 0.01), "yaw": fposmod(float(row["yaw"]) - float(anchor["yaw"]), 360.0)})

		if bool(row.get("fit", false)):
			rest[-1]["fit"] = true   # a tap: placed by its exact spot, like a pipe run

		if row.has("len"):   # a pipe run (Dave 19 Dec 2026: pipes go in plans): its length and slope; its turn kept to the hundredth of a degree
			rest[-1]["len"] = snappedf(float(row["len"]), 0.001)
			rest[-1]["pitch"] = snappedf(float(row.get("pitch", 0.0)), 0.01)
			rest[-1]["yaw"] = snappedf(float(rest[-1]["yaw"]), 0.01)

	rest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dy"]) < float(b["dy"]) if absf(float(a["dy"]) - float(b["dy"])) > 0.05 else Vector2(a["dx"], a["dz"]).length() < Vector2(b["dx"], b["dz"]).length())
	pieces.append_array(rest)

	var skipped: int = 0

	for row in others:
		for member in members:
			if (member["pos"] as Vector3).distance_to(row["pos"]) <= LINK_M and bool(row.get("piece", false)):
				skipped += 1
				break

	return {"plan": {"name": "", "pieces": pieces}, "skipped": skipped}


# Where each piece goes when the anchor is set at `at`, turned `yaw_deg`: [{"bp", "pos", "yaw"}], the anchor first, then upward.
static func placements(plan: Dictionary, at: Vector3, yaw_deg: float) -> Array:
	var out: Array = []
	var turn: float = deg_to_rad(yaw_deg)

	for piece in plan["pieces"]:
		var offset: Vector3 = Vector3(float(piece["dx"]), float(piece["dy"]), float(piece["dz"])).rotated(Vector3.UP, turn)
		var placed: Dictionary = {"bp": int(piece["bp"]), "pos": at + offset, "yaw": int(round(fposmod(float(piece["yaw"]) + yaw_deg, 360.0))) % 360}

		if piece.has("lift"):
			placed["lift"] = int(piece["lift"])   # the anchor foundation's own lift steps (a raised building: Dave 19 Dec 2026, town hall); the wheel adds to it

		out.append(placed)

		if piece.has("len") or bool(piece.get("fit", false)):   # a pipe run or a tap: sent with its exact turn, length and slope (held_item._plan_step)
			out[-1]["yaw_f"] = fposmod(float(piece["yaw"]) + yaw_deg, 360.0)
			out[-1]["len"] = float(piece.get("len", 0.0))
			out[-1]["pitch"] = float(piece.get("pitch", 0.0))

	return out

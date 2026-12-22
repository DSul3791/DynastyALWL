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
const LINK_M := 6.0          # a row with no footprint (a pipe run, a tap, a state not in structures.json): its middle this close to a member's joins
const TOUCH_M := 0.3         # two footprints this close (or overlapping) touch: the same building. A neighbour a step away is not part of it
const STOREY_LINK_M := 5.5   # and their heights this close: a wall on its foundation, a roof on its wall, the next storey (4 m walls; a 45-degree roof panel sits 5.0 m over its wall: 0.5 m spare for float error)
const MAX_PIECES := 1000     # was 160: a town hall or a large house lost its far pieces with no word (client audit 22 Dec 2026). A plan of 1000 is about 80 KB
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
# that no blueprint makes (kit pieces), they are left out, "cut": the building had more than MAX_PIECES}. Only the aimed building is kept: pieces
# join when their footprints touch (_touch), so a shed or a house beside it is not part of the plan. `cfg`: structures.json (PlacementRules.load_config).
static func capture(rows: Array, bp_of_state: Dictionary, near: Vector3, cfg: Dictionary = {}) -> Dictionary:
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

	var members: Array = _joined(usable, usable.find(start), cfg if not cfg.is_empty() else PlacementRules.load_config())
	var cut: bool = members.size() > MAX_PIECES   # more of the building than a plan holds: the pieces nearest the aimed one are kept, and the save says so

	if cut:
		members.resize(MAX_PIECES)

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
	var box: AABB = AABB(members[0]["pos"], Vector3.ZERO)

	for member in members:
		box = box.expand(member["pos"])

	box = box.grow(LINK_M)

	for row in others:
		if not box.has_point(row["pos"]):
			continue   # far from the building: no member is within LINK_M (a town has thousands of rows)

		for member in members:
			if (member["pos"] as Vector3).distance_to(row["pos"]) <= LINK_M and bool(row.get("piece", false)):
				skipped += 1
				break

	return {"plan": {"name": "", "pieces": pieces}, "skipped": skipped, "cut": cut}


# The rows of `usable` joined to usable[first] through touching pieces, the first first, then outward (breadth first: a cut keeps the nearest).
# A grid of BUCKET_M cells keeps it to the pieces nearby (a town has thousands of rows).
const BUCKET_M := 8.0
const REACH_MAX_M := 6.5   # the farthest a footprint corner lies from its middle (a 12 m beam: 6 m) or a row with none joins (LINK_M 6 m)


static func _joined(usable: Array, first: int, cfg: Dictionary) -> Array:
	var buckets: Dictionary = {}
	var at_pos: PackedVector3Array = PackedVector3Array()   # the rows' spots read once (a town has thousands of rows; Dictionary reads are the slow part)

	for i in usable.size():
		var p: Vector3 = usable[i]["pos"]
		at_pos.append(p)
		var cell: Vector2i = Vector2i(floori(p.x / BUCKET_M), floori(p.z / BUCKET_M))

		if not buckets.has(cell):
			buckets[cell] = PackedInt32Array()

		buckets[cell].append(i)

	var shapes: Dictionary = {}   # row index -> _shape, made only for the rows near the building
	var seen: Dictionary = {first: true}
	var order: Array = [first]
	var at: int = 0
	var span: int = ceili((2.0 * REACH_MAX_M + TOUCH_M) / BUCKET_M)
	var tall: float = maxf(STOREY_LINK_M, LINK_M)

	while at < order.size():
		var i: int = order[at]
		at += 1
		var here: Vector3 = at_pos[i]
		var cell: Vector2i = Vector2i(floori(here.x / BUCKET_M), floori(here.z / BUCKET_M))

		if not shapes.has(i):
			shapes[i] = _shape(usable[i], cfg)

		var near_m: float = float(shapes[i]["reach"]) + REACH_MAX_M + TOUCH_M   # no row past this can touch row i

		for cx in range(cell.x - span, cell.x + span + 1):
			for cz in range(cell.y - span, cell.y + span + 1):
				for j in buckets.get(Vector2i(cx, cz), PackedInt32Array()):
					var there: Vector3 = at_pos[j]

					if absf(there.y - here.y) > tall or absf(there.x - here.x) > near_m or absf(there.z - here.z) > near_m or seen.has(j):
						continue

					if not shapes.has(j):
						shapes[j] = _shape(usable[j], cfg)

					if _touch(usable[i], shapes[i], usable[j], shapes[j]):
						seen[j] = true
						order.append(j)

	return order.map(func(k: int) -> Dictionary: return usable[k])


# A row's footprint on the ground as world corners, and how far they reach from its middle. {"corners": []} when it has none to go by.
static func _shape(row: Dictionary, cfg: Dictionary) -> Dictionary:
	var def: Dictionary = PlacementRules.structure_of_state(cfg, int(row["state"]))

	if def.is_empty() or row.has("len") or bool(row.get("fit", false)) or not (def.has("footprint_x") or def.has("footprint_z")):
		return {"corners": [], "reach": LINK_M}   # a pipe run's length is not its footprint: the middle rule

	var corners: Array = []
	var reach: float = 0.0

	var locals: Array = PlacementRules.corners_of(def)
	locals.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.angle() < q.angle())   # round the edge in order: corners_of lists a box's corners row by row

	for local in locals:
		corners.append(PlacementRules.world_of(row, local))
		reach = maxf(reach, (local as Vector2).length())

	return {"corners": corners, "reach": reach}


# Two rows of one building: heights within a storey, and footprints that touch (no axis of either separates them by more than TOUCH_M).
# A row with no footprint joins by its middle (LINK_M), as every row did before 22 Dec 2026.
static func _touch(a: Dictionary, sa: Dictionary, b: Dictionary, sb: Dictionary) -> bool:
	if (sa["corners"] as Array).is_empty() or (sb["corners"] as Array).is_empty():
		return (a["pos"] as Vector3).distance_to(b["pos"]) <= LINK_M

	if absf(float(a["pos"].y) - float(b["pos"].y)) > STOREY_LINK_M:
		return false

	var flat: Vector2 = Vector2(float(a["pos"].x) - float(b["pos"].x), float(a["pos"].z) - float(b["pos"].z))
	var reach_ab: float = float(sa["reach"]) + float(sb["reach"]) + TOUCH_M

	if flat.length_squared() > reach_ab * reach_ab:
		return false   # the circles round both footprints do not meet: the cheap test first (an inn has hundreds of pieces nearby)

	for poly in [sa["corners"], sb["corners"]]:
		for k in (poly as Array).size():
			var edge: Vector2 = (poly[(k + 1) % poly.size()] as Vector2) - (poly[k] as Vector2)

			if edge.length_squared() < 0.0001:
				continue

			var axis: Vector2 = Vector2(-edge.y, edge.x).normalized()
			var lo_a: float = INF
			var hi_a: float = -INF
			var lo_b: float = INF
			var hi_b: float = -INF

			for p in sa["corners"]:
				lo_a = minf(lo_a, axis.dot(p))
				hi_a = maxf(hi_a, axis.dot(p))

			for p in sb["corners"]:
				lo_b = minf(lo_b, axis.dot(p))
				hi_b = maxf(hi_b, axis.dot(p))

			if lo_b - hi_a > TOUCH_M or lo_a - hi_b > TOUCH_M:
				return false

	return true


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

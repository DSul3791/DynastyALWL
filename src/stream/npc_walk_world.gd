extends RefCounted

# The solid world a server NPC walks in (Dave 31 Dec 2026: "npcs are not paying attention to physics regarding stuff on the ground. they are
# walking right through the logs, the trees the other people ... through buildings right through the walls ... they should be path finding
# around stuff"; R-NPC-SAME-RULES). Plan: /mnt/project-files/design/NPC_PATHING_PLAN.md (S1 solid world, S2 way finding).
#
# Every thing near a walker is one shape: a turned rectangle or a circle, with a foot height and a top that may be flat, a ramp (stairs) or a
# dome (a boulder, a heap). One rule then covers walls, stations, foundations, stairs, trunks, log piles, heaps and boulders, as a player's body
# meets them: a shape whose top is no more than STEP_UP_M over the feet is stood on (a foundation, a single log, the next stair tread); a shape
# whose top is higher and whose foot is under the head is solid (a wall, a trunk, a log pile, a foundation's high side on a slope).
# Pure reads: the caller (server_npcs.gd) owns the walker and asks step() for each move and way() for a route.

const STEP_UP_M := 0.5        # the player's own step (data/movement.json step_up_m): a 0.3 m foundation, a log, a stair tread
const DROP_M := 1.2           # the most a walker steps down from a ledge (a waist-high edge); higher is refused
const BODY_M := 0.3           # a person's half width (animals use wall_margin_m 0.3)
const HEAD_M := 1.8           # a shape whose foot is this far over the feet is overhead (an upper floor, a roof)
const MAX_SLOPE := 0.9        # rise over run on bare ground (steering.gd MAX_SLOPE)
const SUB_M := 0.5            # a long stride is walked in pieces this long (0.5 Hz town walkers take 2.2 m strides)
const SEG_M := 0.2            # a stride is checked this often for a thin wall (structure_grid STEP_M)
const SNAP_CELL_M := 8.0      # walkers in one 8 m cell share one shape list
const SNAP_REACH_M := 14.0    # a shared list holds the shapes within this of its cell's middle (cell half diagonal 5.7 + a 2.2 m stride + slack)
const SNAP_LIFE_MS := 2500    # a shared list is read again after this (sim) time: a felled tree, a new wall (longer than a 0.5 Hz walker's 2 s step)
const BIG_HALF_M := 6.0       # the widest footprint half diagonal looked for round a point (a 8 x 8 m station); a 4 m foundation is 2.83
const FIRE_R := 0.7           # a camp fire's ring: nobody walks through a fire
const TURNS := [0.0, 0.5236, -0.5236, 1.0472, -1.0472, 1.5708, -1.5708]   # radians off the direct line (steering.gd TURNS)

const LyingLogs := preload("res://src/shared/lying_logs.gd")
const LogPile := preload("res://src/shared/log_pile.gd")
const PileRules := preload("res://src/shared/pile_rules.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const BoulderWear := preload("res://src/shared/boulder_wear.gd")

enum Top { FLAT, RAMP, DOME, HEAP }

var ground: Callable          # (x, z) -> the ground as dug and filled (edited_ground.height), or a town tunnel's floor
var deep_water: Callable      # (x, z) -> true where the water is too deep to wade (as npcs.blocked was)
var trunks: Callable          # (point Vector3, reach m) -> [[root Vector3, trunk radius m, height m], ...] standing trees (terrain_server _arrow_trunks)
var items = null              # ServerItems: placed pieces, fires, log piles, loose logs, heaps and boulders (read only)
var cfg: Dictionary = {}
var extra_shapes: Array = []  # tests: shapes added to every gather (rect(), circle())

var _snaps: Dictionary = {}   # Vector2i cell -> {"ms": int, "shapes": Array}
var path_budget_usec: int = 4000   # fine A* time a server frame (plan 3.8); frame_start() refills it
var _budget_left: int = 4000
var paths_made: int = 0       # tests and the stress report
var paths_put_off: int = 0
var blocked_by: String = ""   # what refused the last refused stride ("wall_section", "tree", "slope", "water", ...): the stuck notes
var last_short: bool = false  # the last way() ended at the open cell nearest a goal inside something (plan 3.4 item 5)
var _items_seen: Dictionary = {}   # world id -> [signature, shapes]: a piece's shapes are built once, not at every list rebuild (Lane A 8e8775c3 p99)
var _rebuilds_left: int = 0
var _frame_usec: int = 0      # walk time this frame (list rebuilds and way finding)
var _cost_max_usec: int = 0
var _cost_frames: int = 0
var _cost_ways: int = 0
var _cost_rebuilds: int = 0
var _cost_print_ms: int = 0
var cost_print_s: float = 300.0   # a "walk cost:" line this often (0: never)


const REBUILDS_A_FRAME := 3   # shared lists rebuilt in one frame at most; past it a stale list serves on, up to SNAP_MOST_MS old
const SNAP_MOST_MS := 10000
const REBUILD_USEC := 2000     # past this much walk time in a frame, a stale list serves on (Lane A 33b3f13c: a 108 ms walk frame on d101)


# True while this frame has route time left (server_npcs: its coarse way round waits for it too).
func has_budget() -> bool:
	return _budget_left > 0


# Route time spent outside way() (server_npcs._round_path), taken from this frame's budget and counted in the walk cost.
func charge(usec: int) -> void:
	_budget_left -= usec
	_frame_usec += usec


func frame_start() -> void:
	_budget_left = path_budget_usec
	_rebuilds_left = REBUILDS_A_FRAME
	_cost_max_usec = maxi(_cost_max_usec, _frame_usec)
	_frame_usec = 0
	_cost_frames += 1

	if cost_print_s > 0.0 and Time.get_ticks_msec() - _cost_print_ms >= int(cost_print_s * 1000.0):
		if _cost_print_ms > 0:
			print("walk cost: max frame %.2f ms over %d frames; %d routes, %d list rebuilds, %d put off (all time)" % [float(_cost_max_usec) / 1000.0, _cost_frames, _cost_ways, _cost_rebuilds, paths_put_off])

		_cost_print_ms = Time.get_ticks_msec()
		_cost_max_usec = 0
		_cost_frames = 0
		_cost_ways = 0
		_cost_rebuilds = 0


# --- Shapes ---

# A shape: {"x", "z", "c", "s" (cos and sin of the turn: local x = dx c - dz s, local z = dx s + dz c, as structure_grid and
# PlacementRules.local_of), "hx", "hz" (half sizes; hz 0 and "r" for a circle), "foot", "top", "top_kind" (Top), "rise" (RAMP: from the foot end at
# local +z to the top end at local -z), "fire" (solid whatever its height), "town_door" (a shut door of a town building: a town walker passes)}.
# "br": the radius of a circle round the footprint (a quick cull).
static func rect(x: float, z: float, yaw_deg: float, hx: float, hz: float, foot: float, top: float) -> Dictionary:
	var turn: float = deg_to_rad(yaw_deg)
	return {"x": x, "z": z, "c": cos(turn), "s": sin(turn), "hx": hx, "hz": hz, "r": 0.0, "br": Vector2(hx, hz).length(), "foot": foot, "top": top, "top_kind": Top.FLAT}


static func circle(x: float, z: float, r: float, foot: float, top: float) -> Dictionary:
	return {"x": x, "z": z, "c": 1.0, "s": 0.0, "hx": 0.0, "hz": 0.0, "r": r, "br": r, "foot": foot, "top": top, "top_kind": Top.FLAT}


# True when the segment from (x0, z0) to (x1, z1) comes within `m` of the footprint (a rectangle grown square by m: a little wider at its corners).
static func meets(sh: Dictionary, x0: float, z0: float, x1: float, z1: float, m: float) -> bool:
	var ax: float = x0 - float(sh["x"])
	var az: float = z0 - float(sh["z"])
	var bx: float = x1 - float(sh["x"])
	var bz: float = z1 - float(sh["z"])

	if float(sh["r"]) > 0.0:
		var d: Vector2 = Vector2(bx - ax, bz - az)
		var t: float = clampf(-(ax * d.x + az * d.y) / maxf(d.length_squared(), 0.000001), 0.0, 1.0)
		return Vector2(ax + d.x * t, az + d.y * t).length() <= float(sh["r"]) + m

	var c: float = float(sh["c"])
	var s: float = float(sh["s"])
	var p0: Vector2 = Vector2(ax * c - az * s, ax * s + az * c)
	var p1: Vector2 = Vector2(bx * c - bz * s, bx * s + bz * c)
	var half: Vector2 = Vector2(float(sh["hx"]) + m, float(sh["hz"]) + m)
	var t0: float = 0.0
	var t1: float = 1.0

	for k in 2:   # slabs: x, then z
		var a: float = p0[k]
		var d: float = p1[k] - a

		if absf(d) < 0.000001:
			if absf(a) > half[k]:
				return false

			continue

		var u: float = (-half[k] - a) / d
		var v: float = (half[k] - a) / d
		t0 = maxf(t0, minf(u, v))
		t1 = minf(t1, maxf(u, v))

		if t0 > t1:
			return false

	return true


# How far (x, z) lies outside the shape's footprint (0 inside), in metres.
static func outside(sh: Dictionary, x: float, z: float) -> float:
	var dx: float = x - float(sh["x"])
	var dz: float = z - float(sh["z"])

	if float(sh["r"]) > 0.0:
		return maxf(sqrt(dx * dx + dz * dz) - float(sh["r"]), 0.0)

	var lx: float = absf(dx * float(sh["c"]) - dz * float(sh["s"])) - float(sh["hx"])
	var lz: float = absf(dx * float(sh["s"]) + dz * float(sh["c"])) - float(sh["hz"])
	return Vector2(maxf(lx, 0.0), maxf(lz, 0.0)).length()


# The shape's top over (x, z) (at its nearest edge point when (x, z) is outside it).
static func top_at(sh: Dictionary, x: float, z: float) -> float:
	var kind: int = int(sh["top_kind"])

	if kind == Top.FLAT:
		return float(sh["top"])

	var dx: float = x - float(sh["x"])
	var dz: float = z - float(sh["z"])

	if kind == Top.RAMP:
		var lz: float = clampf(dx * float(sh["s"]) + dz * float(sh["c"]), -float(sh["hz"]), float(sh["hz"]))
		return float(sh["foot"]) + float(sh["rise"]) * (0.5 - lz / maxf(2.0 * float(sh["hz"]), 0.01))

	var t: float = clampf(sqrt(dx * dx + dz * dz) / maxf(float(sh["r"]), 0.01), 0.0, 1.0)
	var h: float = float(sh["top"]) - float(sh["foot"])

	if kind == Top.DOME:
		return float(sh["foot"]) + h * sqrt(1.0 - t * t)

	return float(sh["foot"]) + h * PileRules.profile(t)


# --- The shapes near a point ---

# The shapes within SNAP_REACH_M of the 8 m cell holding `at`: shared by every walker in that cell for SNAP_LIFE_MS.
func shapes_near(at: Vector3) -> Array:
	var cell: Vector2i = Vector2i(floori(at.x / SNAP_CELL_M), floori(at.z / SNAP_CELL_M))
	var now: int = SimTime.msec()
	var kept: Dictionary = _snaps.get(cell, {})

	if not kept.is_empty() and (now - int(kept["ms"]) < SNAP_LIFE_MS or ((_rebuilds_left <= 0 or _frame_usec >= REBUILD_USEC) and now - int(kept["ms"]) < SNAP_MOST_MS)):
		return kept["shapes"]   # fresh, or this frame's rebuilds are spent (a stale list one frame more)

	var started: int = Time.get_ticks_usec()
	var mid: Vector3 = Vector3((float(cell.x) + 0.5) * SNAP_CELL_M, at.y, (float(cell.y) + 0.5) * SNAP_CELL_M)
	var shapes: Array = gather(mid, SNAP_REACH_M)
	_snaps[cell] = {"ms": now, "shapes": shapes}
	_rebuilds_left -= 1
	_cost_rebuilds += 1
	_frame_usec += Time.get_ticks_usec() - started

	if _snaps.size() > 256:   # old cells nobody walks in any more
		for key in _snaps.keys():
			if now - int(_snaps[key]["ms"]) >= SNAP_LIFE_MS:
				_snaps.erase(key)

	return shapes


# Every shape within `reach` of `at` (a box, not a circle): placed pieces, fires, logs, heaps, boulders, standing trunks.
func gather(at: Vector3, reach: float) -> Array:
	var out: Array = []

	if items != null:
		for id in items._ids_near(at, reach + BIG_HALF_M):
			var it: Variant = items._items.get(id, null)

			if it == null:
				continue

			var p: Vector3 = it["pos"]

			if (absf(p.x - at.x) > reach + BIG_HALF_M or absf(p.z - at.z) > reach + BIG_HALF_M) and not (int(it.get("count", 1)) >= 2 and not it.has("struct")):
				continue   # a log run is measured by its first log: kept, its shape is wherever its logs lie (review #3203)

			out.append_array(_item_shapes(int(id), it))

	for sh in extra_shapes:
		if absf(float(sh["x"]) - at.x) <= reach + float(sh["br"]) and absf(float(sh["z"]) - at.z) <= reach + float(sh["br"]):
			out.append(sh)

	if trunks.is_valid():
		for t in trunks.call(at, reach * 1.42):
			var root: Vector3 = t[0]
			var trunk: Dictionary = circle(root.x, root.z, float(t[1]), root.y - 0.5, root.y + float(t[2]))
			trunk["what"] = "tree"
			out.append(trunk)

	return out


# The shapes of one world item, built again only when its place, kind, count or fire changed.
func _item_shapes(id: int, it: Dictionary) -> Array:
	var st: Variant = it.get("struct", null)
	var sig: Array = [it["pos"], int(it.get("count", 1)), it.has("fire"), it.get("rot_y", 0.0), it.get("number", 0), it.has("skid"), it.has("fall"), it.get("by", ""),
		str((st as Dictionary).get("kind", "")) if st is Dictionary else "", (st as Dictionary).has("site") if st is Dictionary else false,
		(st as Dictionary).get("yaw", 0.0) if st is Dictionary else 0.0, (st as Dictionary).get("owner", "") if st is Dictionary else ""]
	var seen: Variant = _items_seen.get(id, null)

	if seen != null and seen[0] == sig:
		return seen[1]

	if _items_seen.size() > 40000:
		_items_seen.clear()

	var made: Array = []
	_add_item(made, id, it)

	for sh in made:
		if not sh.has("what"):
			sh["what"] = "fire" if it.has("fire") else ("log pile" if int(it.get("count", 1)) >= 2 else "item %d" % id)   # a log, boulder or heap: the stuck notes
	_items_seen[id] = [sig, made]
	return made


func _add_item(out: Array, id: int, it: Dictionary) -> void:
	var p: Vector3 = it["pos"]

	if it.has("fire"):
		if (it["fire"] as Dictionary).has("marks"):
			return   # a bandit camp's boot prints: walked over

		if items != null and items.has_method("_is_hearth") and items._is_hearth(it):
			return   # a Fireplace's hearth fire (Dave 1 Jan 2027) lies inside its Fireplace: no ring. shortcut: the Fireplace itself has no NPC walk shape yet (not in SOLID_LOOKS), as before the hearth

		var f: Dictionary = circle(p.x, p.z, FIRE_R, p.y - 0.2, p.y + 0.4)
		f["fire"] = true
		out.append(f)
		return

	if it.has("boulder"):
		var r: float = BoulderWear.size_left(float(it["boulder"].get("radius", 0.0)), int(it["count"]), int(it["boulder"].get("total", it["count"])))

		if r > 0.0:
			var b: Dictionary = circle(p.x, p.z, r, p.y, p.y + items._rock_share_of(it["boulder"], r) * r)   # a shaped rock: its stamped top (RockShape)
			b["top_kind"] = Top.DOME
			out.append(b)

		return

	if it.has("struct"):
		_add_piece(out, it, id)
		return

	if items._loose_log(it):
		var lr: float = items._log_r(it)
		var yaw: float = rad_to_deg(float(it.get("rot_y", fposmod(float(id) * items.GOLDEN_ANGLE, TAU))))

		if int(it["count"]) >= 2:   # a log pile or run (R-RES-LOG-PILES): its logs side by side along local z from the first
			var edges: Vector2 = LogPile.span(int(it["count"]), lr)
			var turn: float = deg_to_rad(yaw)
			var mid_z: float = (edges.x + edges.y) * 0.5   # along the pile's local z: world (sin, cos) turned by its yaw (Basis(UP, yaw) * (0, 0, 1))
			var shape: Dictionary = rect(p.x + sin(turn) * mid_z, p.z + cos(turn) * mid_z, yaw, LyingLogs.LOG_HALF_M, (edges.y - edges.x) * 0.5, p.y, p.y + LogPile.height(int(it["count"]), lr))
			out.append(shape)
		else:   # one log or a felled trunk: stepped over when no thicker than a step (a player steps over it), else solid along its length
			var half: float = float(it.get("trunk_m", 2.0 * LyingLogs.LOG_HALF_M)) * 0.5
			out.append(rect(p.x, p.z, yaw, half, lr, p.y, p.y + 2.0 * lr))

		return

	var heap_r: float = items._cone_radius_of(int(it.get("number", -1)), int(it.get("count", 0))) if it.has("number") else 0.0

	if heap_r > 0.3:   # a heap of stone, ore or gathered goods (R-ITEM-PILE-HEAP)
		var heap: Dictionary = circle(p.x, p.z, heap_r, p.y, p.y + PileRules.pile_height(heap_r))
		heap["top_kind"] = Top.HEAP
		out.append(heap)


# A placed piece, when a player meets it as a body does (the client gives it a solid or a floor): a blocks_walk piece (walls, windows, heavy
# stations, shut doors and gates: structure_grid), a SOLID_LOOKS station (inventory_view: chest, workbench, chopping block, tool rack, vice), a
# solid_drawn piece (to its solid_top_m), or a floor, foundation or stair flight a walker stands on. Never: doorway frames and open gates (no
# blocks_walk: walked through, as structure_grid), rugs, trenches and other walkover pieces, wall-hung pieces, roofs, blueprint sites (walked
# through until finished: server_items._grid_add), roads, paths, plots, fallow soil, pipes, carts, and bridges (shortcut: a bridge's deck and
# ramps are not stood on yet, so a walker wades or goes round as before; plan slice S6).
const SOLID_LOOKS := ["chest", "workbench", "chopping_block", "tool_rack", "vice"]   # inventory_view.gd SOLID_LOOKS: keep the two lists the same
const WALL_KINDS := ["wall", "fence", "door", "glass", "pillar", "railing", "beam", "wall_top"]   # never let through for a goal beside them


func _add_piece(out: Array, it: Dictionary, id: int = -1) -> void:
	var st: Dictionary = it["struct"]

	if st.has("site") or st.has("bridge") or bool(st.get("road", false)):
		return

	if items._carts != null and not items._carts.vehicle_of(it).is_empty():
		return   # a cart, barrow or wagon goes where it is pulled: its puller walks beside it (it is no wall)

	var kind: String = str(st.get("kind", ""))
	var def: Dictionary = items._structures.get(kind, {})

	if def.is_empty() or bool(def.get("walkover", false)) or str(def.get("attach_to", "")) != "":
		return

	var pk: String = str(def.get("piece_kind", ""))
	var stairs: bool = _is_stairs(def)
	var floorish: bool = bool(def.get("foundation", false)) or pk == "floor" or stairs
	var drawn: bool = bool(def.get("solid_drawn", false))

	if not (bool(def.get("blocks_walk", false)) or floorish or drawn or str(def.get("look", "")) in SOLID_LOOKS):
		return

	var p: Vector3 = it["pos"]
	var yaw: float = float(st.get("yaw", 0.0))
	var box: Array = PlacementRules._box(def, p, yaw)
	var half: Vector2 = box[1]

	if bool(def.get("blocks_walk", false)) and def.has("grid_x"):
		half.x = float(def["grid_x"]) * 0.5   # a shut door stops across its whole frame, jambs too (structure_grid, BUGLIST-002)

	var top: float = float(box[4])

	if drawn and not bool(def.get("blocks_walk", false)):
		top = p.y + minf(float(def.get("solid_top_m", 2.2)), 2.2)   # inventory_view _add_drawn_solid: the rock pile's rim, low enough to step onto

	var shape: Dictionary = rect(p.x, p.z, yaw, half.x, half.y, float(box[3]), top)

	if stairs:
		shape["top_kind"] = Top.RAMP
		shape["rise"] = float(def.get("height_m", 4.0))
		shape["top"] = p.y + float(def.get("height_m", 4.0))

	if pk in WALL_KINDS:
		shape["wall"] = true

	if def.has("toggle") and bool(def.get("blocks_walk", false)) and (items.town_key(str(it.get("by", ""))) or items.town_key(str(st.get("owner", "")))):
		shape["town_door"] = id   # a town walker passes a town's own shut door; server_npcs._town_doors opens it as a player does (S4)

	shape["what"] = kind
	out.append(shape)


# A stair flight by its own data, not its name (Dave 1 Jan 2027, live: NPCs ignored the 2x2 stairs): the placement stairs rule's mark
# (floor_grid: its top end snaps to a landing, PlacementRules.stair_top_spot) and a rise (height_m). Every flight, steps and 2x2 ones too,
# and any future one, is a ramp from its foot to height_m with no walk code of its own.
static func _is_stairs(def: Dictionary) -> bool:
	return bool(def.get("floor_grid", false)) and not bool(def.get("piece", false)) and float(def.get("height_m", 0.0)) > 0.0


# --- Reads on a shape list ---

# Where a body whose feet are at `from_y` stands at (x, z): the ground, or the highest shape top under the point within a step up.
func stand_y(shapes: Array, x: float, z: float, from_y: float) -> float:
	var best: float = float(ground.call(x, z)) if ground.is_valid() else from_y

	for sh in shapes:
		if sh.has("fire") or outside(sh, x, z) > 0.0:
			continue

		var t: float = top_at(sh, x, z)

		if t > best and t <= from_y + STEP_UP_M + 0.01 and float(sh["foot"]) < from_y + HEAD_M:
			best = t

	return best


# True when a body with its feet at `y` may not stand at (x, z): deep water, or a shape (grown by BODY_M) whose top is over a step and whose foot
# is under the head. `goal`: the walk's own goal: a shape no more than BODY_M from it never blocks the walk (the chair, bench, tree or station it
# is going to), except a wall, fence or door (review #3203: a stool by a wall opened the whole wall). `town`: a town walker passes a town's shut doors.
func solid(shapes: Array, x: float, z: float, y: float, goal: Vector3 = Vector3.INF, town: bool = false, water: bool = true) -> bool:
	if water and deep_water.is_valid() and bool(deep_water.call(x, z)):
		return true

	for sh in shapes:
		if outside(sh, x, z) <= BODY_M and not _passes(sh, goal, town) and _tall_at(sh, x, z, y):
			return true

	return false


static func _passes(sh: Dictionary, goal: Vector3, town: bool) -> bool:
	if town and sh.has("town_door"):
		return true

	return goal != Vector3.INF and not sh.has("wall") and not sh.has("fire") and outside(sh, goal.x, goal.z) <= BODY_M


static func _tall_at(sh: Dictionary, x: float, z: float, y: float) -> bool:
	if float(sh["foot"]) >= y + HEAD_M:
		return false   # overhead

	return sh.has("fire") or top_at(sh, x, z) > y + STEP_UP_M + 0.01


# True when the stride from (x0, z0) to (x1, z1) is refused by a shape: it comes within BODY_M of a shape too high to step onto (a long stride
# cannot jump a thin wall). One segment test a shape; a ramp, dome or heap (its top changes along the way) is read every SEG_M. A walker already
# within BODY_M of a shape (it arrived at a chair, a wall went up beside it) may still step along it or away from it, never nearer or into it
# (review #3203: it froze there). A walker with its centre inside a footprint (a pile grew round it) may walk out: never nearer the middle.
# With per_ground, each shape is judged from the ground at its own middle (a route on open ground: an uphill wall is not overhead).
func crosses(shapes: Array, x0: float, z0: float, x1: float, z1: float, y_from: float, goal: Vector3 = Vector3.INF, town: bool = false, per_ground: bool = false) -> bool:
	var n: int = maxi(1, ceili(Vector2(x1 - x0, z1 - z0).length() / SEG_M))

	for sh in shapes:
		if not meets(sh, x0, z0, x1, z1, BODY_M) or _passes(sh, goal, town):
			continue

		var y: float = float(ground.call(float(sh["x"]), float(sh["z"]))) if per_ground and ground.is_valid() else y_from

		if float(sh["foot"]) >= y + HEAD_M:
			continue

		var tall: bool = sh.has("fire") or (int(sh["top_kind"]) == Top.FLAT and float(sh["top"]) > y + STEP_UP_M + 0.01)

		if not tall and int(sh["top_kind"]) != Top.FLAT:
			var feet: float = y   # the feet climb with the top while on it (a stair run walked up from its foot, S5)

			for i in range(0, n + 1):
				var t: float = float(i) / float(n)
				var px: float = lerpf(x0, x1, t)
				var pz: float = lerpf(z0, z1, t)
				var off: float = outside(sh, px, pz)

				if off > BODY_M:
					continue

				var tt: float = top_at(sh, px, pz)

				if tt > feet + STEP_UP_M + 0.01:
					tall = true
					break

				if off <= 0.0 and int(sh["top_kind"]) == Top.RAMP:
					feet = maxf(feet, tt)   # a stair run only: a long line over a boulder or heap stays refused (review S5)

		if not tall:
			continue

		var near0: float = outside(sh, x0, z0)

		if near0 <= 0.0:
			var mid := Vector2(float(sh["x"]), float(sh["z"]))

			if Vector2(x1, z1).distance_to(mid) >= Vector2(x0, z0).distance_to(mid) - 0.001:
				continue   # inside: walking out

		elif meets(sh, x0, z0, x0, z0, BODY_M) and outside(sh, x1, z1) >= near0 - 0.001 and not meets(sh, x0, z0, x1, z1, 0.0):
			continue   # already this near: along or away

		blocked_by = str(sh.get("what", sh.get("who", "a shape")))
		return true

	return false


# One move of at most speed x dt metres from `pos` toward `target`, in the shape of Steering.step's answer ({pos, heading, moved, arrived}).
# A long stride is walked in SUB_M pieces, each turning aside up to 90 degrees from what blocks it. Bare ground keeps the slope rule
# (MAX_SLOPE); a step onto or off a shape (a foundation, a stair, a log) may rise STEP_UP_M or drop DROP_M whatever its run.
# `people`: other bodies as circles (server_npcs.gd _people_near, S3): refused like any tall shape, never stood on, never routed round (they move).
func step(pos: Vector3, target: Vector3, speed: float, dt: float, arrive_m: float, heading: float, goal: Vector3 = Vector3.INF, town: bool = false, people: Array = []) -> Dictionary:
	var near_m: float = speed * dt + BODY_M + 0.5
	var shapes: Array = []

	for sh in shapes_near(pos):   # the few shapes this stride can meet
		if absf(float(sh["x"]) - pos.x) <= near_m + float(sh["br"]) and absf(float(sh["z"]) - pos.z) <= near_m + float(sh["br"]):
			shapes.append(sh)

	var at: Vector3 = pos
	var here: float = stand_y(shapes, at.x, at.z, at.y)

	if absf(here - at.y) > 0.05:
		at.y = here   # feet to what is under them (a walker of the old, undug ground, or one on a floor taken down): no move across the ground

	shapes.append_array(people)   # after the feet settle: nobody stands on a person

	var left: float = minf(speed * dt, Vector2(target.x - at.x, target.z - at.z).length())
	var moved: bool = false
	var head: float = heading

	if Vector2(target.x - at.x, target.z - at.z).length() <= arrive_m:
		return {"pos": at, "heading": heading, "moved": false, "arrived": true}

	while left > 0.001:
		var reach: float = minf(left, SUB_M)
		var next: Dictionary = _sub_step(shapes, at, target, reach, goal, town)

		if next.is_empty():
			break

		at = next["pos"]
		head = float(next["heading"])
		moved = true
		left -= reach

		if Vector2(target.x - at.x, target.z - at.z).length() <= arrive_m:
			break

	return {"pos": at, "heading": head, "moved": moved, "arrived": false}


func _sub_step(shapes: Array, at: Vector3, target: Vector3, reach: float, goal: Vector3, town: bool) -> Dictionary:
	var direct: float = atan2(target.z - at.z, target.x - at.x)
	var on_ground: bool = not ground.is_valid() or absf(at.y - float(ground.call(at.x, at.z))) < 0.05
	var slope: float = MAX_SLOPE * reach + 0.05

	for turn in TURNS:
		var angle: float = direct + float(turn)
		var nx: float = at.x + cos(angle) * reach
		var nz: float = at.z + sin(angle) * reach

		if deep_water.is_valid() and bool(deep_water.call(nx, nz)):
			blocked_by = "deep water"
			continue

		if crosses(shapes, at.x, at.z, nx, nz, at.y, goal, town):
			continue

		var ny: float = stand_y(shapes, nx, nz, at.y)

		if is_nan(ny):
			continue

		var bare: bool = on_ground and (not ground.is_valid() or absf(ny - float(ground.call(nx, nz))) < 0.05)
		var up: float = slope if bare else maxf(slope, STEP_UP_M + 0.01)
		var down: float = slope if bare else maxf(slope, DROP_M)

		if ny - at.y > up or at.y - ny > down:
			blocked_by = ("slope" if bare else "step up") if ny > at.y else ("slope" if bare else "drop")
			continue

		return {"pos": Vector3(nx, ny, nz), "heading": angle}

	return {}


# --- Way finding (plan 3.4) ---

const CELL_M := 0.5           # a door is 1.0 to 1.2 m wide: a 0.5 m cell finds the gap
const PAD_M := 8.0            # the box round the walker and the goal grows this much each side
const MAX_CELLS := 96         # cells a side at most (a 48 m box): a farther goal gets a leg of LEG_M
const LEG_M := 30.0           # + 2 x PAD_M stays inside the 48 m box (36 m was clamped at the box's edge)
const WATER_STEP_M := 2.0     # deep water read this often in the box


# A route from `from` toward `to` for a body with its feet at from.y: [Vector3, ...] corner points, the last `to` (or the end of a leg toward
# a goal farther than one box). [to] when the straight line is clear. [] when no way is found in the box. null when this frame's path time is
# spent (walk straight and ask again next step).
func way(from: Vector3, to: Vector3, goal: Vector3 = Vector3.INF, town: bool = false) -> Variant:
	var end: Vector3 = to
	var flat: Vector2 = Vector2(to.x - from.x, to.z - from.z)

	if flat.length() > LEG_M:
		var dir: Vector2 = flat.normalized() * LEG_M
		end = Vector3(from.x + dir.x, from.y, from.z + dir.y)

	var lo: Vector2 = Vector2(minf(from.x, end.x), minf(from.z, end.z)) - Vector2(PAD_M, PAD_M)
	var hi: Vector2 = Vector2(maxf(from.x, end.x), maxf(from.z, end.z)) + Vector2(PAD_M, PAD_M)
	var mid: Vector3 = Vector3((lo.x + hi.x) * 0.5, from.y, (lo.y + hi.y) * 0.5)
	var reach: float = maxf(hi.x - lo.x, hi.y - lo.y) * 0.5
	var started: int = Time.get_ticks_usec()

	if _budget_left <= 0:
		paths_put_off += 1
		return null

	var shapes: Array = gather(mid, reach)
	last_short = false
	_cost_ways += 1

	var bare: bool = ground.is_valid() and absf(from.y - float(ground.call(from.x, from.z))) < 0.05

	if not _line_blocked(shapes, from, end, goal, town, bare):
		_budget_left -= Time.get_ticks_usec() - started
		_frame_usec += Time.get_ticks_usec() - started
		return [end]

	var size: Vector2i = Vector2i(mini(ceili((hi.x - lo.x) / CELL_M), MAX_CELLS), mini(ceili((hi.y - lo.y) / CELL_M), MAX_CELLS))
	var grid: AStarGrid2D = AStarGrid2D.new()
	grid.region = Rect2i(Vector2i.ZERO, size)
	grid.cell_size = Vector2(CELL_M, CELL_M)
	grid.offset = lo + Vector2(CELL_M, CELL_M) * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	_mark_shapes(grid, size, lo, shapes, from.y, bare, goal, town)
	_mark_water(grid, size, lo)
	var a: Vector2i = _open_near(grid, size, lo, Vector2(from.x, from.z))
	var b: Vector2i = _open_near(grid, size, lo, Vector2(end.x, end.z))
	var b_moved: bool = b != Vector2i(clampi(floori((end.x - lo.x) / CELL_M), 0, size.x - 1), clampi(floori((end.z - lo.y) / CELL_M), 0, size.y - 1))
	var out: Array = []

	if a.x >= 0 and b.x >= 0:
		var cells: PackedVector2Array = grid.get_point_path(a, b)

		if not cells.is_empty():
			out = _smooth(shapes, from, cells, goal, town, bare)

			if end == to and b_moved:
				last_short = true   # the goal is inside something: the route ends at the nearest open cell, within an E reach (plan 3.4 item 5)
			elif end == to and Vector2(to.x - (out[-1] as Vector3).x, to.z - (out[-1] as Vector3).z).length() > 0.01:
				out.append(to)   # the cell's middle, then the goal itself (the job's own arrive rule decides how near)

	_budget_left -= Time.get_ticks_usec() - started
	_frame_usec += Time.get_ticks_usec() - started
	paths_made += 1
	return out


func _line_blocked(shapes: Array, from: Vector3, to: Vector3, goal: Vector3, town: bool, bare: bool = false) -> bool:
	return crosses(shapes, from.x, from.z, to.x, to.z, from.y, goal, town, bare) or _water_on_line(from, to)


func _water_on_line(from: Vector3, to: Vector3) -> bool:
	if not deep_water.is_valid():
		return false

	var n: int = maxi(1, ceili(Vector2(to.x - from.x, to.z - from.z).length() / WATER_STEP_M))

	for i in range(1, n + 1):
		var t: float = float(i) / float(n)

		if bool(deep_water.call(lerpf(from.x, to.x, t), lerpf(from.z, to.z, t))):
			return true

	return false


# Closes the cells a solid shape covers (grown by BODY_M), only within each shape's own box: no read per cell of every shape.
func _mark_shapes(grid: AStarGrid2D, size: Vector2i, lo: Vector2, shapes: Array, from_y: float, bare: bool, goal: Vector3, town: bool) -> void:
	for sh in shapes:
		if _passes(sh, goal, town):
			continue

		var y: float = float(ground.call(float(sh["x"]), float(sh["z"]))) if bare else from_y   # on open ground each shape is judged from the ground at its own foot (review #3203: an uphill foundation closed)

		if float(sh["foot"]) >= y + HEAD_M or (not sh.has("fire") and int(sh["top_kind"]) == Top.FLAT and float(sh["top"]) <= y + STEP_UP_M + 0.01):
			continue   # overhead, or stepped onto all over (a foundation on level ground, a single log)

		var spread: float = (float(sh["r"]) if float(sh["r"]) > 0.0 else Vector2(float(sh["hx"]), float(sh["hz"])).length()) + BODY_M
		var c0: Vector2i = Vector2i(maxi(floori((float(sh["x"]) - spread - lo.x) / CELL_M), 0), maxi(floori((float(sh["z"]) - spread - lo.y) / CELL_M), 0))
		var c1: Vector2i = Vector2i(mini(floori((float(sh["x"]) + spread - lo.x) / CELL_M), size.x - 1), mini(floori((float(sh["z"]) + spread - lo.y) / CELL_M), size.y - 1))

		for i in range(c0.x, c1.x + 1):
			for j in range(c0.y, c1.y + 1):
				var cx: float = lo.x + (float(i) + 0.5) * CELL_M
				var cz: float = lo.y + (float(j) + 0.5) * CELL_M

				if not meets(sh, cx, cz, cx, cz, BODY_M):
					continue   # the same square growth as crosses(), so a route never ends in a corner a stride refuses (review #3203)

				if int(sh["top_kind"]) == Top.RAMP and outside(sh, cx, cz) <= 0.0:
					continue   # on the stair run: walked up from its foot (crosses() climbs it); its sides and high end stay shut (S5)

				if sh.has("fire") or top_at(sh, cx, cz) > y + STEP_UP_M + 0.01:
					grid.set_point_solid(Vector2i(i, j))


func _mark_water(grid: AStarGrid2D, size: Vector2i, lo: Vector2) -> void:
	if not deep_water.is_valid():
		return

	var per: int = maxi(1, int(WATER_STEP_M / CELL_M))

	for i in range(0, size.x, per):
		for j in range(0, size.y, per):
			var cx: float = lo.x + (float(i) + float(per) * 0.5) * CELL_M
			var cz: float = lo.y + (float(j) + float(per) * 0.5) * CELL_M

			if bool(deep_water.call(cx, cz)):
				for a in range(i, mini(i + per, size.x)):
					for b in range(j, mini(j + per, size.y)):
						grid.set_point_solid(Vector2i(a, b))


# The open cell nearest `at`: its own, else the nearest within 3 cells (a goal inside a wall site, a pile to load from: plan 3.4 item 5).
static func _open_near(grid: AStarGrid2D, size: Vector2i, lo: Vector2, at: Vector2) -> Vector2i:
	var c: Vector2i = Vector2i(clampi(floori((at.x - lo.x) / CELL_M), 0, size.x - 1), clampi(floori((at.y - lo.y) / CELL_M), 0, size.y - 1))

	if not grid.is_point_solid(c):
		return c

	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = INF

	for dx in range(-4, 5):
		for dz in range(-4, 5):
			var n: Vector2i = c + Vector2i(dx, dz)

			if n.x < 0 or n.y < 0 or n.x >= size.x or n.y >= size.y or grid.is_point_solid(n):
				continue

			var d: float = (lo + (Vector2(n) + Vector2(0.5, 0.5)) * CELL_M).distance_to(at)

			if d < best_d:
				best_d = d
				best = n

	return best


# Cell middles to corner points: a point is kept only where the straight line from the last kept one to the next would meet something.
func _smooth(shapes: Array, from: Vector3, cells: PackedVector2Array, goal: Vector3, town: bool, bare: bool = false) -> Array:
	var out: Array = []
	var last: Vector3 = from

	for k in range(1, cells.size()):
		var next: Vector3 = Vector3(cells[k].x, from.y, cells[k].y)

		if crosses(shapes, last.x, last.z, next.x, next.z, from.y, goal, town, bare):
			var corner: Vector3 = Vector3(cells[k - 1].x, from.y, cells[k - 1].y)
			out.append(corner)
			last = corner

	out.append(Vector3(cells[-1].x, from.y, cells[-1].y))
	return out

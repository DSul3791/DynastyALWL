extends SceneTree

# QA #156 (build 13556: "when building roofs, won't snap to correct place/orientation"): every roof piece snaps to its support on a building turned
# any way (0, 90, 180, 270 and 30 degrees), to the right place and facing, by the shared rules the ghost and the server both use (Rules.snap,
# Rules.roof_hip_pick). Panels on a wall top (both sides, rising, falling, hung under it, the player looking up to 30 degrees off square), on a ceiling's
# edges and offered over a room; roof corners on the four corners of a square of walls, on the eaves outside them and near the aim's reach; inside
# corners; gable ends; triangle roofs on post and wall tops. What is expected is built from the building's own transform and each look's own end points
# (piece_look: a panel rises toward its -Z), never from the snap's sums.
#   godot --headless --path . --script res://src/worldgen/tools/test_roof_snap_rotations.gd

const Rules := preload("res://src/shared/placement_rules.gd")

const YAWS := [0, 90, 180, 270, 30]
const ORIGIN := Vector3(300.0, 10.3, 300.0)   # the building's middle at its walls' feet
const WALL_M := 4.0                           # a wall's height (checked against the data below)
const RUN_M := 2.0                            # a panel's run, and its width
const TOL_M := 0.01
const DIRS := [Vector3(0.0, 0.0, -1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0)]   # DIRS[i] is the -Z of a piece turned i * 90

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var cfg: Dictionary = Rules.load_config()
	check(is_equal_approx(float(cfg["structures"]["wall_section"]["height_m"]), WALL_M), "the wall these checks build is %.1f m high" % WALL_M)
	_panel_checks(cfg)
	_ceiling_edge_checks(cfg)
	_room_turn_checks(cfg)
	_corner_checks(cfg)
	_valley_checks(cfg)
	_gable_checks(cfg)
	_triangle_checks(cfg)
	_pillar_ceiling_checks(cfg)
	print("test_roof_snap_rotations: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The kinds of the structure rows of `piece_kind`.
func _kinds(cfg: Dictionary, piece_kind: String) -> Array:
	var out: Array = []

	for kind in cfg["structures"]:
		var row: Variant = cfg["structures"][kind]

		if typeof(row) == TYPE_DICTIONARY and str(row.get("piece_kind", "")) == piece_kind:
			out.append(str(kind))

	return out


func _state(cfg: Dictionary, kind: String) -> int:
	return int(cfg["structures"][kind]["state"])


func _frame(yaw: int, origin: Vector3 = ORIGIN) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(float(yaw))), origin)


func _row(cfg: Dictionary, kind: String, frame: Transform3D, local: Vector3, yaw: int) -> Dictionary:
	return {"pos": frame * local, "state": _state(cfg, kind), "yaw": float(posmod(yaw, 360))}


# The rise of a roof piece over its 2 m run: a Roof 45 rises 2 m, a Roof 65 (26.565 degrees) 1 m.
func _rise(cfg: Dictionary, kind: String) -> float:
	return 1.0 if float(cfg["structures"][kind]["slope_deg"]) < 30.0 else 2.0


# "" when `answer` ([spot, yaw, ...]) is turned `want_yaw` and puts each of `points` ([the point in the piece's own space, where it must be]) there.
func _wrong(answer: Array, want_yaw: int, points: Array) -> String:
	if answer.size() < 3:
		return "no answer"

	if posmod(int(answer[1]) - want_yaw, 360) != 0:
		return "turned %d, not %d (%s)" % [int(answer[1]), posmod(want_yaw, 360), str(answer)]

	var piece: Transform3D = _frame(int(answer[1]), answer[0] as Vector3)

	for p in points:
		var got: Vector3 = piece * (p[0] as Vector3)

		if got.distance_to(p[1] as Vector3) > TOL_M:
			return "its point %s is at %s, not %s (%s)" % [str(p[0]), str(got), str(p[1]), str(answer)]

	return ""


func _note(bad: Array, label: String, why: String) -> void:
	if why != "":
		bad.append(label + ": " + why)


func _report(bad: Array, what: String) -> void:
	check(bad.is_empty(), what + ("" if bad.is_empty() else " (%d wrong, first: %s)" % [bad.size(), str(bad[0])]))


# A panel's ends, low at +Z and high at -Z, for a panel whose anchored end is `edge` and whose way up is `up` (a unit world direction).
func _panel_points(edge: Vector3, up: Vector3, rise: float, falling: bool) -> Array:
	var run: Vector3 = up * RUN_M + Vector3(0.0, rise, 0.0)
	var low: Vector3 = edge - run if falling else edge
	return [[Vector3(0.0, -rise * 0.5, RUN_M * 0.5), low], [Vector3(0.0, rise * 0.5, -RUN_M * 0.5), low + run]]


# Snap a panel at `cursor` and compare; on a right answer, the answer must also snap to itself (the client sends the ghost's middle).
func _panel_case(cfg: Dictionary, kit: String, cursor: Vector3, facing: int, rows: Array, mode: int, want_yaw: int, points: Array) -> String:
	var answer: Array = Rules.snap(cfg, kit, cursor, posmod(facing, 360), rows, mode)

	if not bool(answer[2]):
		return "rests on nothing (%s)" % str(answer)

	var why: String = _wrong(answer, want_yaw, points)

	if why == "":
		var again: Array = Rules.snap(cfg, kit, answer[0], int(answer[1]), rows, mode)

		if (again[0] as Vector3).distance_to(answer[0] as Vector3) > TOL_M or int(again[1]) != int(answer[1]):
			why = "does not snap to itself (%s then %s)" % [str(answer), str(again)]

	return why


func _panel_checks(cfg: Dictionary) -> void:
	var panels: Array = _kinds(cfg, Rules.ROOF_PANEL_KIND)
	check(panels.size() >= 16, "every tier's 45 and 65 roof panel is checked (%d rows)" % panels.size())

	for kind in panels:
		var kit: String = str(cfg["structures"][kind]["kit"])
		var rise: float = _rise(cfg, kind)
		var bad: Array = []

		for yaw in YAWS:
			var frame: Transform3D = _frame(yaw)
			var wall: Array = [_row(cfg, "wall_section", frame, Vector3.ZERO, yaw)]
			var top: Vector3 = frame * Vector3(0.0, WALL_M, 0.0)

			for side in [0, 2]:   # rising toward the wall's -Z, then toward its +Z: from either side of the wall
				var up: Vector3 = frame.basis * (DIRS[side] as Vector3)
				var want: int = yaw + side * 90

				for off in [-30, 0, 30]:   # the player looks off square: the panel still lines up with the wall
					for mode in [0, 1]:
						var label: String = "building %d, side %d, looking %d off, mode %d" % [yaw, side, off, mode]
						var cursor: Vector3 = top + frame.basis * Vector3(0.1, 0.0, 0.1)
						_note(bad, label, _panel_case(cfg, kit, cursor, want + off, wall, mode, want, _panel_points(top, up, rise, mode == 1)))

				# Aimed clearly at the other way on the edge (#2682): under it outside, the panel hangs from the top whatever the wheel; over it inside, it rises.
				var under: Vector3 = top - up * 0.7 + Vector3(0.0, -0.4, 0.0)
				var over: Vector3 = top + up * 0.7 + Vector3(0.0, 0.4, 0.0)
				_note(bad, "building %d, side %d, hung under the top" % [yaw, side], _panel_case(cfg, kit, under, want, wall, 0, want, _panel_points(top, up, rise, true)))
				_note(bad, "building %d, side %d, raised over the top" % [yaw, side], _panel_case(cfg, kit, over, want, wall, 1, want, _panel_points(top, up, rise, false)))

		_report(bad, "%s: on a wall top, at every building turn" % kind)


func _ceiling_edge_checks(cfg: Dictionary) -> void:
	for kind in _kinds(cfg, Rules.ROOF_PANEL_KIND):
		var kit: String = str(cfg["structures"][kind]["kit"])
		var rise: float = _rise(cfg, kind)
		var bad: Array = []

		for yaw in YAWS:
			var frame: Transform3D = _frame(yaw)
			var ceiling: Array = [_row(cfg, "floor_section", frame, Vector3.ZERO, yaw)]

			for e in 4:   # each edge of the 2 m cell
				var out: Vector3 = frame.basis * (DIRS[e] as Vector3)
				var edge: Vector3 = ORIGIN + out + Vector3(0.0, Rules.CEILING_TOP_M, 0.0)

				for turn in [0, 2]:   # rising out over the edge, or in over the cell
					var up: Vector3 = out if turn == 0 else -out
					var want: int = yaw + (e + turn) * 90

					for mode in [0, 1]:
						var label: String = "building %d, edge %d, rising %s, mode %d" % [yaw, e, "out" if turn == 0 else "in", mode]
						_note(bad, label, _panel_case(cfg, kit, edge - out * 0.2, want, ceiling, mode, want, _panel_points(edge, up, rise, mode == 1)))

		_report(bad, "%s: on a ceiling's edges, at every building turn" % kind)


# From inside a room the panel is first offered over the room (held_item adds roof_panel_room_turn to the player's facing), from outside as faced.
func _room_turn_checks(cfg: Dictionary) -> void:
	var bad: Array = []
	var def: Dictionary = Rules.structure_of_kit(cfg, "thatch_roof_kit")

	for yaw in YAWS:
		var frame: Transform3D = _frame(yaw)
		var rows: Array = [_row(cfg, "log_foundation", frame, Vector3(0.0, -0.3, 0.0), yaw), _row(cfg, "wall_section", frame, Vector3(1.0, 0.0, 2.0), yaw)]
		var cursor: Vector3 = frame * Vector3(1.0, WALL_M, 1.9)

		for facing in [[yaw, 0], [yaw + 180, 180]]:   # looking into the building, then out of it through the wall
			var got: int = Rules.roof_panel_room_turn(cfg, def, cursor, posmod(int(facing[0]), 360), 0, rows)

			if got != int(facing[1]):
				bad.append("building %d, facing %d: turn %d, want %d" % [yaw, posmod(int(facing[0]), 360), got, int(facing[1])])

	_report(bad, "a panel on a room's wall top is first offered over the room, at every building turn")


# A square room 4 m across, two walls a side.
func _square_walls(cfg: Dictionary, yaw: int) -> Array:
	var frame: Transform3D = _frame(yaw)
	var out: Array = []

	for s in [-1.0, 1.0]:
		for t in [-1.0, 1.0]:
			out.append(_row(cfg, "wall_section", frame, Vector3(t, 0.0, s * 2.0), yaw))
			out.append(_row(cfg, "wall_section", frame, Vector3(s * 2.0, 0.0, t), yaw + 90))

	return out


# The turn (from the building's) of a corner whose faces rise toward -sx and -sz of the building: its low point on the (sx, sz) side.
func _corner_turn(sx: int, sz: int) -> int:
	if sx > 0:
		return 0 if sz > 0 else 90

	return 270 if sz > 0 else 180


# A corner pick (and Rules.snap of its kit) at `cursor`: the shape `want_kind`, turned `want_yaw`, its points where `points` say; it snaps to itself.
func _corner_case(cfg: Dictionary, kit: String, cursor: Vector3, rows: Array, mode: int, want_kind: String, want_yaw: int, points: Array) -> String:
	var def: Dictionary = Rules.structure_of_kit(cfg, kit)
	var got: Array = Rules.roof_hip_pick(cfg, def, cursor, mode, rows)
	var why: String = _wrong(got, want_yaw, points)

	if why != "":
		return why

	if str(got[2]) != want_kind:
		return "shape %s, not %s" % [str(got[2]), want_kind]

	var snapped: Array = Rules.snap(cfg, kit, cursor, 0, rows, mode)

	if not bool(snapped[2]) or (snapped[0] as Vector3).distance_to(got[0] as Vector3) > TOL_M or int(snapped[1]) != int(got[1]):
		return "snap says %s, the pick %s" % [str(snapped), str(got)]

	var again: Array = Rules.roof_hip_pick(cfg, def, got[0], mode, rows, int(got[1]))

	if again.size() < 3 or (again[0] as Vector3).distance_to(got[0] as Vector3) > TOL_M or int(again[1]) != int(got[1]):
		return "does not snap to itself (%s then %s)" % [str(got), str(again)]

	return ""


func _corner_checks(cfg: Dictionary) -> void:
	var corners: Array = []

	for kind in _kinds(cfg, Rules.ROOF_HIP_KIND):
		if not bool(cfg["structures"][kind].get("valley", false)) and float(cfg["structures"][kind]["slope_deg"]) > 30.0:
			corners.append(kind)

	check(corners.size() >= 7, "every tier's roof corner is checked (%d)" % corners.size())

	for id in corners:
		var kit: String = str(cfg["structures"][id]["kit"])
		var bad: Array = []

		for yaw in YAWS:
			var frame: Transform3D = _frame(yaw)
			var walls: Array = _square_walls(cfg, yaw)

			for sx in [-1, 1]:
				for sz in [-1, 1]:
					var want_yaw: int = yaw + _corner_turn(sx, sz)

					for mode in [0, 1]:   # 45 by the wheel, then 65
						var shape: String = id if mode == 0 else str(id) + "_65"
						var rise: float = _rise(cfg, shape)
						var label: String = "building %d, corner %d %d, %s" % [yaw, sx, sz, shape]
						# On the walls: low outer corner on the walls' corner, high inner corner over the room's middle.
						var points: Array = [[Vector3(1.0, -rise * 0.5, 1.0), frame * Vector3(2.0 * sx, WALL_M, 2.0 * sz)], [Vector3(-1.0, rise * 0.5, -1.0), frame * Vector3(0.0, WALL_M + rise, 0.0)]]
						_note(bad, label, _corner_case(cfg, kit, frame * Vector3(1.2 * sx, WALL_M + 0.3, 1.2 * sz), walls, mode, shape, want_yaw, points))
						# #2725: found from near the edge of the aim's reach (1.3 m past its middle, outward), nothing from further.
						_note(bad, label + ", aimed 1.3 m off", _wrong(Rules.roof_hip_pick(cfg, Rules.structure_of_kit(cfg, kit), frame * Vector3(1.92 * sx, WALL_M, 1.92 * sz), mode, walls), want_yaw, points))

						if not Rules.roof_hip_pick(cfg, Rules.structure_of_kit(cfg, kit), frame * Vector3(2.2 * sx, WALL_M, 2.2 * sz), mode, walls).is_empty():
							bad.append(label + ": a corner found 1.7 m past its middle")

					# On the eaves: two panels falling outward from the walls, the corner outside them, its high inner corner on the building's corner.
					for panel in ["thatch_roof", "thatch_roof_65"]:
						var rise: float = _rise(cfg, panel)
						var shape: String = id if panel == "thatch_roof" else str(id) + "_65"
						var eaves: Array = walls.duplicate()
						eaves.append(_row(cfg, panel, frame, Vector3(sx, WALL_M - rise * 0.5, 3.0 * sz), yaw + (0 if sz > 0 else 180)))
						eaves.append(_row(cfg, panel, frame, Vector3(3.0 * sx, WALL_M - rise * 0.5, sz), yaw + (90 if sx > 0 else 270)))
						var points: Array = [[Vector3(-1.0, rise * 0.5, -1.0), frame * Vector3(2.0 * sx, WALL_M, 2.0 * sz)], [Vector3(1.0, -rise * 0.5, 1.0), frame * Vector3(4.0 * sx, WALL_M - rise, 4.0 * sz)]]

						for mode in [0, 1]:   # the panels set the shape, not the wheel
							_note(bad, "building %d, eave corner %d %d beside %s, mode %d" % [yaw, sx, sz, panel, mode], _corner_case(cfg, kit, frame * Vector3(3.0 * sx, WALL_M - rise * 0.5, 3.0 * sz), eaves, mode, shape, want_yaw, points))

		_report(bad, "%s: on all four corners of a square of walls and on its eaves, at every building turn" % id)


func _valley_checks(cfg: Dictionary) -> void:
	var valleys: Array = []

	for kind in _kinds(cfg, Rules.ROOF_HIP_KIND):
		if bool(cfg["structures"][kind].get("valley", false)):
			valleys.append(kind)

	check(valleys.size() >= 14, "every tier's inside corner is checked (%d)" % valleys.size())

	for id in valleys:
		var kit: String = str(cfg["structures"][id]["kit"])
		var rise: float = _rise(cfg, id)
		var bad: Array = []

		for yaw in YAWS:
			var frame: Transform3D = _frame(yaw)

			for sx in [-1, 1]:
				for sz in [-1, 1]:   # two walls meeting at the building's middle, the runs on them rising toward sz and sx
					var walls: Array = [_row(cfg, "wall_section", frame, Vector3(-sx, 0.0, 0.0), yaw), _row(cfg, "wall_section", frame, Vector3(0.0, 0.0, -sz), yaw + 90)]
					var points: Array = [[Vector3(1.0, -rise * 0.5, 1.0), frame * Vector3(0.0, WALL_M, 0.0)], [Vector3(-1.0, rise * 0.5, -1.0), frame * Vector3(2.0 * sx, WALL_M + rise, 2.0 * sz)]]
					_note(bad, "building %d, inside corner %d %d" % [yaw, sx, sz], _corner_case(cfg, kit, frame * Vector3(1.2 * sx, WALL_M + 0.3, 1.2 * sz), walls, 0, id, yaw + _corner_turn(-sx, -sz), points))

		_report(bad, "%s: inside the angle of two walls, at every building turn" % id)


# A gable end on the end wall, beside the panel rising from the eave wall: upright along the end wall, rising the panel's way.
func _gable_checks(cfg: Dictionary) -> void:
	var gables: Array = []

	for kind in _kinds(cfg, Rules.ROOF_GABLE_KIND):
		if not str(kind).ends_with("_2"):
			gables.append(kind)

	check(gables.size() >= 14, "every tier's gable end is checked (%d)" % gables.size())

	for id in gables:
		var kit: String = str(cfg["structures"][id]["kit"])
		var rise: float = _rise(cfg, id)
		var panel: String = "thatch_roof" if rise > 1.5 else "thatch_roof_65"
		var bad: Array = []

		for yaw in YAWS:
			var frame: Transform3D = _frame(yaw)
			var rows: Array = [_row(cfg, "wall_section", frame, Vector3.ZERO, yaw), _row(cfg, "wall_section", frame, Vector3(1.0, 0.0, -1.0), yaw + 90), _row(cfg, panel, frame, Vector3(0.0, WALL_M + rise * 0.5, -1.0), yaw)]
			var points: Array = [[Vector3(1.0, 0.0, 0.0), frame * Vector3(1.0, WALL_M, 0.0)], [Vector3(-1.0, rise, 0.0), frame * Vector3(1.0, WALL_M + rise, -2.0)]]
			_note(bad, "building %d" % yaw, _corner_case(cfg, kit, frame * Vector3(1.1, WALL_M, -1.0), rows, 0, id, yaw + 270, points))

		_report(bad, "%s: on the end wall under the roof's side, at every building turn" % id)


# A triangle roof over a triangle foundation, on each of its three sides: the eave on the post tops (or a wall) at that side's ends, the apex over the
# opposite corner.
func _triangle_checks(cfg: Dictionary) -> void:
	var roofs: Array = _kinds(cfg, Rules.ROOF_TRI_KIND)
	check(roofs.size() >= 14, "every tier's 45 and 65 triangle roof is checked (%d)" % roofs.size())
	var r: float = 4.0 / (2.0 * sqrt(3.0))   # a 4 m triangle's middle to a side
	var deck: float = 10.3
	var eave: float = deck + WALL_M
	check(is_equal_approx(float(cfg["structures"]["stone_pillar"]["height_m"]), WALL_M), "the post these checks build is %.1f m high" % WALL_M)

	for kind in roofs:
		var kit: String = str(cfg["structures"][kind]["kit"])
		var rise: float = 3.0 * r * (1.0 if float(cfg["structures"][kind]["slope_deg"]) > 30.0 else 0.5)
		var bad: Array = []

		for yaw in YAWS:
			var frame: Transform3D = _frame(yaw, Vector3(400.0, deck, 400.0))
			var base: Dictionary = _row(cfg, "stone_triangle_foundation", frame, Vector3(0.0, -0.3, 0.0), yaw)
			var all_posts: Array = [base]

			for corner in [Vector3(0.0, 0.0, -2.0 * r), Vector3(-2.0, 0.0, r), Vector3(2.0, 0.0, r)]:
				all_posts.append(_row(cfg, "stone_pillar", frame, corner, yaw))

			for turn in [0, 120, 240]:
				var side: Transform3D = _frame(yaw + turn, frame.origin)   # the side's own frame: its eave on +Z
				var points: Array = [[Vector3(-2.0, 0.0, r), side * Vector3(-2.0, WALL_M, r)], [Vector3(2.0, 0.0, r), side * Vector3(2.0, WALL_M, r)], [Vector3(0.0, rise, -2.0 * r), side * Vector3(0.0, WALL_M + rise, -2.0 * r)]]
				var posts: Array = [base, _row(cfg, "stone_pillar", side, Vector3(-2.0, 0.0, r), yaw), _row(cfg, "stone_pillar", side, Vector3(2.0, 0.0, r), yaw)]
				var wall: Array = [base, _row(cfg, "wall_section", side, Vector3(-1.0, 0.0, r), yaw + turn)]   # half the side is enough to hold it
				var cursor: Vector3 = frame * Vector3(0.3, 1.0, -0.4)

				for supports in [["two posts", posts], ["a wall", wall], ["three posts", all_posts]]:   # three posts: the side nearest the player's turn
					var answer: Array = Rules.snap(cfg, kit, cursor, posmod(yaw + turn + 40, 360), supports[1])
					var label: String = "building %d, side %d, on %s" % [yaw, turn, supports[0]]

					if not bool(answer[2]):
						bad.append(label + ": rests on nothing (%s)" % str(answer))
						continue

					_note(bad, label, _wrong(answer, yaw + turn, points))
					_note(bad, label + ", snapped again", _wrong(Rules.snap(cfg, kit, answer[0], int(answer[1]), supports[1]), yaw + turn, points))

					if absf((answer[0] as Vector3).y - eave) > TOL_M:
						bad.append(label + ": its eave at %.3f, not %.3f" % [(answer[0] as Vector3).y, eave])

		_report(bad, "%s: on every side of a triangle foundation, at every building turn" % kind)


# The flat roof on posts: a ceiling cell on the top of a post at a foundation's corner turns with the building (its corner offsets were on world axes).
func _pillar_ceiling_checks(cfg: Dictionary) -> void:
	var bad: Array = []

	for yaw in YAWS:
		var frame: Transform3D = _frame(yaw, Vector3(300.0, 10.0, 300.0))

		for sx in [-1, 1]:
			for sz in [-1, 1]:
				var rows: Array = [_row(cfg, "log_foundation", frame, Vector3.ZERO, yaw), _row(cfg, "stone_pillar", frame, Vector3(2.0 * sx, 0.3, 2.0 * sz), yaw)]
				var want: Vector3 = frame * Vector3(sx, 0.3 + WALL_M, sz)
				var got: Array = Rules.snap(cfg, "floor_section_kit", want, posmod(yaw, 360), rows)

				if not bool(got[2]) or (got[0] as Vector3).distance_to(want) > TOL_M or posmod(int(got[1]) - yaw, 90) != 0:
					bad.append("building %d, corner %d %d: %s, not %s" % [yaw, sx, sz, str(got), str(want)])

	_report(bad, "a ceiling on a corner post's top lies over the building, at every building turn")

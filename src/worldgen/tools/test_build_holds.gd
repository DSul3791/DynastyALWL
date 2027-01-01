extends SceneTree

# What players build holds together (physical world audit round 5, 23 Nov 2026):
# - a ceiling aimed at a wall top sits on the walls (it fell to the foundation floor: snap knew only the foundation's anchors), and aimed at the floor stays there;
# - a wall under a roof corner or a ceiling that rests on it alone cannot be taken down ("Take down what stands on it first."); one with nothing on it can;
# - a closed room of every tier (foundation, eight walls, four ceilings or four roof corners) lets no daylight through: rays from inside hit a drawn face
#   (log walls showed light at every join, log ceilings a 4 cm gap, the log foundation's deck and sills slits).
#   godot --headless --path . --script res://src/worldgen/tools/test_build_holds.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var items
var said: Array = []
var cfg: Dictionary


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func place(kit: String, at: Vector3, yaw: int = 0) -> int:
	said.clear()
	var next: int = items._next_id
	items.report_position(1, Vector3(at.x, maxf(10.0, at.y - 3.0), at.z + 0.5))
	items.place_piece(1, kit, at, yaw, 0)
	return next if items._items.has(next) else -1


func take_down(id: int) -> bool:
	said.clear()

	if not items._items.has(id):
		return false

	items.report_position(1, Vector3(items._items[id]["pos"].x, maxf(10.0, items._items[id]["pos"].y - 1.5), items._items[id]["pos"].z))   # within reach of the piece (a 4 m wall puts the panels 7 m up)
	items._take_down(1, items.inventory_of(1), id)
	return not items._items.has(id)


# A 4 x 4 m room at (x, 500): the foundation and its eight walls. Returns [foundation id, the wall ids by their anchor].
func room(x: float, wall_kit: String, base_kit: String) -> Array:
	var base: int = place(base_kit, Vector3(x, 10.0, 500.0))
	var walls: Dictionary = {}

	for a in cfg["structures"][str(Rules.structure_of_kit(cfg, base_kit)["kind"])]["anchors"]["wall"]:
		walls[Vector2i(int(a[0]), int(a[1]))] = place(wall_kit, Vector3(x + float(a[0]) + 0.2 * signf(float(a[0])), 10.3, 500.0 + float(a[1]) + 0.2 * signf(float(a[1]))), int(a[2]))

	return [base, walls]


func tris(node: Node, xf: Transform3D, out: PackedVector3Array) -> void:
	var here: Transform3D = xf * ((node as Node3D).transform if node is Node3D else Transform3D.IDENTITY)

	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and (node as MeshInstance3D).visible:
		for p in (node as MeshInstance3D).mesh.get_faces():
			out.append(here * p)

	for child in node.get_children():
		tris(child, here, out)


# How many of `n` rays from `from`, spread evenly over the sphere, meet none of the drawn faces of pieces `ids`.
func escapes(view, ids: Array, from: Vector3, n: int) -> int:
	var faces: PackedVector3Array = PackedVector3Array()

	for id in ids:
		var it: Dictionary = items._items[id]
		var model: Node3D = view._model_for_state(int(cfg["structures"][str(it["struct"]["kind"])]["state"]), {})
		tris(model, Transform3D(Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))), it["pos"]), faces)
		model.free()

	var out: int = 0
	var turn: float = PI * (3.0 - sqrt(5.0))

	for i in n:
		var y: float = 1.0 - (float(i) + 0.5) / float(n) * 2.0
		var r: float = sqrt(1.0 - y * y)
		var d: Vector3 = Vector3(cos(turn * i) * r, y, sin(turn * i) * r)
		var k: int = 0
		var hit: bool = false

		while k < faces.size() and not hit:
			hit = Geometry3D.ray_intersects_triangle(from, d, faces[k], faces[k + 1], faces[k + 2]) != null
			k += 3

		if not hit:
			out += 1

	return out


func _init() -> void:
	cfg = Rules.load_config()
	var dir: String = "user://test_build_holds"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "buildholds001")
	items.free_build = true
	var top: float = 10.3 + float(items._structures["wall_section"]["height_m"])   # the wall top (anchor_top is a slab's or a ceiling's)

	# Ceilings: aimed at a wall top (by the wall, as the aim ray lands) they sit on it; aimed at the floor they lie on the foundation.
	var a: Array = room(1000.0, "wall_section_kit", "foundation_section_kit")
	var ceilings: Array = []

	for c in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		ceilings.append(place("floor_section_kit", Vector3(1000.0 + c[0], top, 500.0 + c[1] * 1.9)))

	check(ceilings.all(func(id): return id > 0 and absf(float(items._items[id]["pos"].y) - top) < 0.01), "four ceilings aimed at the wall tops sit on them, %.1f m up (%s)" % [top, str(ceilings.map(func(id): return items._items[id]["pos"] if id > 0 else said))])
	var b: Array = room(1020.0, "wall_section_kit", "foundation_section_kit")
	var low: int = place("floor_section_kit", Vector3(1019.0, 10.3, 499.0))
	check(low > 0 and absf(float(items._items[low]["pos"].y) - 10.3) < 0.01, "a ceiling aimed at the foundation floor lies on it (%s)" % str(items._items[low]["pos"] if low > 0 else said))

	# Taking a wall down: one cell keeps its other wall, so the first wall comes down; then the cell's last wall holds it up and stays.
	var walls: Dictionary = a[1]
	check(take_down(int(walls[Vector2i(-1, -2)])), "a wall comes down while the ceiling on it rests on another wall too")
	# A ceiling beside another ceiling is held by it too (R-BUILD ceilings snap beside ceilings, QA #130), so the other three come down first.
	check([1, 2, 3].all(func(k): return take_down(int(ceilings[k]))), "the three other ceilings come down")
	check(not take_down(int(walls[Vector2i(-2, -1)])) and said.has("Take down what stands on it first."), "the ceiling's last wall stays, saying why (%s)" % str(said))
	check(take_down(int(ceilings[0])) and take_down(int(walls[Vector2i(-2, -1)])), "with the ceiling gone the wall comes down")

	# Roof corners on a room's wall tops: each corner rests on two walls; taking one of them down would leave the corner in the air.
	var c: Array = room(1040.0, "thatch_wall_kit", "thatch_floor_kit")
	var corners: Array = []

	for k in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		corners.append(place("thatch_roof_corner_kit", Vector3(1040.0 + k[0] * 1.2, top + 0.5, 500.0 + k[1] * 1.2)))

	check(corners.all(func(id): return id > 0), "four roof corners close the room (%s)" % str(corners))
	var under: int = int((c[1] as Dictionary)[Vector2i(1, 2)])
	check(not take_down(under) and items._items.has(under) and said.has("Take down what stands on it first."), "a wall under a roof corner stays, saying why (%s)" % str(said))
	var free_wall: int = int((b[1] as Dictionary)[Vector2i(2, 1)])
	check(take_down(free_wall), "a wall with nothing on it comes down")

	# A 4 m double doorway closes two cells: a ceiling over either sits on its top, and the doorway then holds that ceiling up.
	var d_base: int = place("thatch_floor_kit", Vector3(1060.0, 10.0, 500.0))
	var double: int = place("thatch_double_doorway", Vector3(1060.0, 10.3, 497.8), 0)
	check(d_base > 0 and double > 0 and str(items._items[double]["struct"]["kind"]) == "thatch_double_doorway", "a double doorway stands along one side (%s)" % str(said))
	var over: int = place("floor_section_kit", Vector3(1059.0, top, 498.1))
	check(over > 0 and absf(float(items._items[over]["pos"].y) - top) < 0.01, "a ceiling by the double doorway's top sits on it (%s)" % str(items._items[over]["pos"] if over > 0 else said))
	check(not take_down(double) and said.has("Take down what stands on it first."), "and the double doorway holding it up stays (%s)" % str(said))

	# A roof panel rising from a wall top: the wall stays while the panel is on it.
	place("wall_section_kit", Vector3(1080.0, 10.0, 500.0), 0)
	var lone: int = items._next_id - 1
	var panel: int = place("thatch_roof_kit", Vector3(1080.0, 13.6, 500.1), 0)
	check(panel > 0 and not take_down(lone) and said.has("Take down what stands on it first."), "a wall under a roof panel stays (%s)" % str(said))
	check(take_down(panel) and take_down(lone), "the panel comes off, then the wall")

	# The cost of the check: a street of ten roofed rooms side by side, a wall in the middle of it asked.
	var sx: float = 3000.0
	var street_wall: int = -1

	for n in 10:
		var r: Array = room(sx + 4.0 * n, "wall_section_kit", "foundation_section_kit")

		for k in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
			place("wooden_roof_corner_kit", Vector3(sx + 4.0 * n + k[0] * 1.2, top + 0.5, 500.0 + k[1] * 1.2), 0)

		if n == 5:
			street_wall = int((r[1] as Dictionary)[Vector2i(1, 2)])

	var t0: int = Time.get_ticks_usec()
	var kept: bool = not take_down(street_wall)
	var took: float = float(Time.get_ticks_usec() - t0) / 1000.0
	check(kept and took < 50.0, "a wall in a street of %d pieces under a roof stays, the check taking %.1f ms (under 50)" % [items._items.size(), took])

	# A second storey (shelter walk, 23 Nov 2026: every upper wall was refused "something is in the way"): walls aimed at the ceilings' top stand on it,
	# and walls aimed at a lower wall's top with no ceiling stand on that top.
	var e: Array = room(1500.0, "wall_section_kit", "foundation_section_kit")
	var up_ceilings: Array = []

	for k in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		up_ceilings.append(place("floor_section_kit", Vector3(1500.0 + k[0], top, 500.0 + k[1] * 1.9)))

	var floor_top: float = top + Rules.CEILING_TOP_M
	var upper: Array = []

	for w in cfg["structures"]["foundation_section"]["anchors"]["wall"]:
		upper.append(place("wall_section_kit", Vector3(1500.0 + float(w[0]) + 0.2 * signf(float(w[0])), floor_top + 0.05, 500.0 + float(w[1]) + 0.2 * signf(float(w[1]))), int(w[2])))

	check(up_ceilings.all(func(id): return id > 0) and upper.all(func(id): return id > 0 and absf(float(items._items[id]["pos"].y) - floor_top) < 0.01), "eight upper walls aimed at the ceilings stand on them, %.2f m up (%s)" % [floor_top, str(upper.map(func(id): return items._items[id]["pos"] if id > 0 else said))])
	var f: Array = room(1520.0, "wall_section_kit", "foundation_section_kit")
	var stacked: int = place("wall_section_kit", Vector3(1521.0, top + 0.05, 502.2), 0)
	check(stacked > 0 and absf(float(items._items[stacked]["pos"].y) - top) < 0.01, "a wall aimed at a lower wall's top stands on it (%s)" % str(items._items[stacked]["pos"] if stacked > 0 else said))
	var again: int = place("wall_section_kit", Vector3(1521.0, 10.35, 502.2), 0)
	check(again < 0, "a wall aimed at the foundation where a wall stands is still refused (%s)" % str(said))
	check(f[0] > 0 and e[0] > 0, "the two rooms stand")
	var t1: int = Time.get_ticks_usec()
	var lower_gone: bool = take_down(int((e[1] as Dictionary)[Vector2i(1, 2)]))
	var took_lower: float = float(Time.get_ticks_usec() - t1) / 1000.0
	check(lower_gone and took_lower < 50.0 and upper.all(func(id): return items._items.has(id)), "a lower wall comes down while the ceiling over it rests on another wall, the upper walls stay, the check taking %.1f ms (under 50)" % took_lower)
	var t2: int = Time.get_ticks_usec()
	var ceiling_kept: bool = not take_down(int(up_ceilings[0]))
	check(ceiling_kept, "a ceiling under upper walls stays, the check taking %.1f ms" % (float(Time.get_ticks_usec() - t2) / 1000.0))
	var under_stack: int = int((f[1] as Dictionary)[Vector2i(1, 2)])
	check(not take_down(under_stack) and said.has("Take down what stands on it first."), "the wall under it stays, saying why (%s)" % str(said))
	check(not take_down(int(up_ceilings[3])) and said.has("Take down what stands on it first."), "a ceiling under upper walls stays, saying why (%s)" % str(said))
	check(take_down(stacked) and take_down(under_stack), "the upper wall comes down, then the one under it")
	var lone_upper: int = place("wall_section_kit", Vector3(1521.0, top + 0.05, 502.2), 0)
	check(lone_upper < 0 or absf(float(items._items[lone_upper]["pos"].y) - top) > 0.01, "with the lower wall gone nothing stands on air there (%s)" % str(items._items[lone_upper]["pos"] if lone_upper > 0 else said))

	# A gable hangs under a roof panel's side and a wall under the gable (newWallPlan.md 4 items 10 and 11, Dave 13 Dec 2026, D11): the panel alone holds the
	# gable up, the gable alone holds the wall, so they come down from the bottom: wall, gable, panel. The north wall at x 2001 is left out of the room.
	var g: Array = room(2000.0, "wall_section_kit", "foundation_section_kit")
	check(take_down(int((g[1] as Dictionary)[Vector2i(1, -2)])), "a room's north wall at x 2001 comes down (nothing on it)")
	var row1: int = place("roof_section_kit", Vector3(1998.1, 14.3, 499.1), 270)
	var row2: int = place("roof_section_kit", Vector3(2000.1, 16.3, 499.1), 270)
	check(row1 > 0 and row2 > 0 and absf(float(items._items[row2]["pos"].y) - 17.3) < 0.01, "two roof panel rows rise from the west wall (%s)" % str(items._items[row2]["pos"] if row2 > 0 else said))
	var hung_gable: int = place("wooden_gable", Vector3(2001.0, 16.5, 498.1), 0)
	check(hung_gable > 0 and (items._items[hung_gable]["pos"] as Vector3).distance_to(Vector3(2001.0, 16.3, 498.0)) < 0.01 and str(items._items[hung_gable]["struct"]["kind"]) == "wooden_gable", "a gable stands under the second row's side with no wall under it, the one shape (%s)" % str(items._items[hung_gable]["pos"] if hung_gable > 0 else said))
	var hung_wall: int = place("wooden_wall_2x2", Vector3(2001.1, 14.4, 498.1), 0)
	check(hung_wall > 0 and (items._items[hung_wall]["pos"] as Vector3).distance_to(Vector3(2001.0, 14.3, 498.0)) < 0.01, "a Wall 2x2 hangs under the gable, its top on the gable's foot (%s)" % str(items._items[hung_wall]["pos"] if hung_wall > 0 else said))
	check(not take_down(row2) and said.has("Take down what stands on it first."), "the panel that alone holds the gable stays, saying why (%s)" % str(said))
	check(not take_down(hung_gable) and said.has("Take down what stands on it first."), "the gable that alone holds the wall stays, saying why (%s)" % str(said))
	check(take_down(hung_wall) and take_down(hung_gable) and take_down(row2), "the hung wall comes down, then the gable, then the panel")

	# A character saved where a rock pile's wider solid now stands (round 5 widened it from 1.2 to 2.5 m) resumes beside it, not in the stones.
	var pile: int = items._next_id
	items.report_position(1, Vector3(5000.0, 10.0, 498.5))
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("rock_pile"), 0, 1, Vector3.ZERO)
	items.place_item(1, items.table.number_of("rock_pile"), Vector3(5000.0, 10.0, 500.0), 0)

	while pile < items._next_id and not (items._items.has(pile) and items._items[pile].has("struct") and str(items._items[pile]["struct"]["kind"]) == "rock_pile"):
		pile += 1

	check(items._items.has(pile), "a rock pile stands (%s)" % str(said))

	if not items._items.has(pile):
		quit(1)
		return

	var key: String = str(items._peer_key[1])
	items._characters[key]["last"] = {"pos": [5000.9, 10.0, 500.4], "left": "quit", "t": 1}
	var back: Array = items.start_position_for(1)
	var pile_def: Dictionary = cfg["structures"]["rock_pile"]
	var out_of_it: bool = back.size() == 3 and not Rules.holds(pile_def, {"pos": items._items[pile]["pos"], "yaw": float(items._items[pile]["struct"]["yaw"])}, Vector3(float(back[0]), float(back[1]), float(back[2])))
	check(out_of_it and Vector2(float(back[0]) - 5000.9, float(back[2]) - 500.4).length() < 2.5, "saved inside the pile's footprint, the character resumes just outside it (%s)" % str(back))

	# A pillar hangs under a ceiling (newWallPlan.md D12): its top is held by the ceiling cells that have its point, so a ceiling cell that is the only holder
	# stays while the pillar hangs from it, and one of several can come down (_holds_up, pillars_hang).
	var hold_room: Array = room(1600.0, "wall_section_kit", "foundation_section_kit")
	var hold_ceilings: Array = []

	for cell in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		hold_ceilings.append(place("floor_section_kit", Vector3(1600.0 + cell[0], top, 500.0 + cell[1] * 1.9)))

	var hung: int = place("wooden_pillar_2m", Vector3(1600.1, top, 500.1))   # aimed at the ceilings' underside (the foundation's own middle point is nearer the floor)
	check(hold_room.size() == 2 and hold_ceilings.all(func(id): return id > 0) and hung > 0 and (items._items[hung]["pos"] as Vector3).is_equal_approx(Vector3(1600.0, top - 2.0, 500.0)), "a Pillar 2 m aimed at the underside of four ceiling cells hangs from their shared corner (%s)" % str(items._items[hung]["pos"] if hung > 0 else said))
	check([0, 1, 2].all(func(k): return take_down(int(hold_ceilings[k]))), "three of the four cells that hold it come down")
	check(not take_down(int(hold_ceilings[3])) and said.has("Take down what stands on it first."), "the last cell that holds it stays while it hangs (%s)" % str(said))
	# Gate review of #2592: a second pillar hung under the first must not let the cell come down (the two would hold each other up in the air).
	var hung_low: int = place("wooden_pillar_1m", Vector3(1600.1, top - 2.9, 500.1))
	check(hung_low > 0 and (items._items[hung_low]["pos"] as Vector3).is_equal_approx(Vector3(1600.0, top - 3.0, 500.0)), "a Pillar 1 m hangs under the hung pillar (%s)" % str(items._items[hung_low]["pos"] if hung_low > 0 else said))
	check(not take_down(int(hold_ceilings[3])), "the last cell still stays while the column of two hangs from it")
	check(not take_down(hung) and take_down(hung_low), "the column comes down from the bottom: the upper pillar stays while one hangs under it")
	check(take_down(hung) and take_down(int(hold_ceilings[3])), "the pillar comes down, then the cell")

	# R-BUILD-SNAP-ALL slice 3: a fence on a ceiling's edge rests on that ceiling, so the ceiling stays while the fence stands on it.
	var deck: int = place("floor_section_kit", Vector3(1700.0, 10.0, 500.0))
	var deck_y: float = float(items._items[deck]["pos"].y) if deck > 0 else 10.0
	var rail: int = place("thatch_fence_kit", Vector3(1700.1, deck_y + 0.1, 501.1))
	check(deck > 0 and rail > 0 and (items._items[rail]["pos"] as Vector3).is_equal_approx(Vector3(1700.0, deck_y + Rules.CEILING_TOP_M, 501.0)), "a fence stands on a lone ceiling's edge (%s)" % str(items._items[rail]["pos"] if rail > 0 else said))
	check(not take_down(deck) and said.has("Take down what stands on it first."), "the ceiling stays while the fence stands on its edge (%s)" % str(said))
	check(take_down(rail) and take_down(deck), "the fence comes down, then the ceiling")

	# TODO B6 support rule: a row of ceilings off one lone wall rests on that wall alone (each cell is snapped to the next, but none reaches the ground
	# without it), so the wall stays; a row between two walls lets either wall come down.
	var solo: int = place("wall_section_kit", Vector3(1800.0, 10.0, 500.0))
	var solo_top: float = (float(items._items[solo]["pos"].y) if solo > 0 else 10.0) + float(items._structures["wall_section"]["height_m"])
	var row_cells: Array = []

	for z in [501.0, 503.0, 505.0]:
		row_cells.append(place("floor_section_kit", Vector3(1800.1, solo_top, z + 0.1)))

	check(solo > 0 and row_cells.all(func(id): return id > 0 and absf(float(items._items[id]["pos"].y) - solo_top) < 0.01), "a row of three ceilings goes out from a lone wall's top (%s)" % str(said))
	check(not take_down(solo) and said.has("Take down what stands on it first."), "the lone wall stays while the row rests on it alone (%s)" % str(said))
	check(not take_down(int(row_cells[1])) and said.has("Take down what stands on it first."), "the middle cell stays while the end cell rests on it alone (review of #3201's RULINGS line; %s)" % str(said))
	check(take_down(int(row_cells[2])) and take_down(int(row_cells[1])) and take_down(int(row_cells[0])) and take_down(solo), "the row comes down from its far end, then the wall")
	var wall_a: int = place("wall_section_kit", Vector3(1820.0, 10.0, 500.0))
	var wall_b: int = place("wall_section_kit", Vector3(1820.0, 10.0, 504.0))
	var span_a: int = place("floor_section_kit", Vector3(1820.1, solo_top, 501.1))
	var span_b: int = place("floor_section_kit", Vector3(1820.1, solo_top, 503.1))
	check(wall_a > 0 and wall_b > 0 and span_a > 0 and span_b > 0, "two ceilings span between two walls (%s)" % str(said))
	check(take_down(wall_a), "one of the two walls comes down: the row still rests on the other (%s)" % str(said))
	var wall_c: int = place("wall_section_kit", Vector3(1840.0, 10.0, 500.0))
	var wall_d: int = place("wall_section_kit", Vector3(1840.0, 10.0, 504.0))
	var site_a: int = place("floor_section_kit", Vector3(1840.1, solo_top, 501.1))
	var site_b: int = place("floor_section_kit", Vector3(1840.1, solo_top, 503.1))

	for sid in [site_a, site_b]:
		if sid > 0:
			items._items[sid]["struct"]["site"] = {"bp": int(items._blueprint_of_kit.get("floor_section_kit", 0)), "have": {}}   # unbuilt blueprint cells

	check(wall_c > 0 and wall_d > 0 and site_a > 0 and site_b > 0 and take_down(wall_c), "under two blueprint ceilings between two walls, one wall comes down (%s)" % str(said))

	# A field of ceilings round a room (6 x 6 cells, review of the middle-cell fix): a take-down asks every ceiling beside the cell at its height, so
	# time one in the field's inner ring; it stays under 50 ms, as a wall's does.
	room(1900.0, "wall_section_kit", "foundation_section_kit")
	var field: Array = []

	for ring in [0, 1, 2]:
		for ix in range(-3, 3):
			for iz in range(-3, 3):
				if maxi(absi(ix * 2 + 1), absi(iz * 2 + 1)) == ring * 2 + 1:
					var cell: int = place("floor_section_kit", Vector3(1901.0 + ix * 2.0 + 0.1, top, 501.0 + iz * 2.0 + 0.1))

					if cell > 0:
						field.append(cell)

	var inner: int = -1

	for id in field:
		var at: Vector3 = items._items[id]["pos"]

		if absf(at.x - 1903.0) < 0.05 and absf(at.z - 501.0) < 0.05:
			inner = id

	var t_field: int = Time.get_ticks_usec()
	take_down(inner)
	var field_ms: float = float(Time.get_ticks_usec() - t_field) / 1000.0
	check(field.size() >= 30 and inner > 0 and field_ms < 50.0, "a take-down in a field of %d ceilings checks its neighbours in %.1f ms (under 50)" % [field.size(), field_ms])

	# No daylight through a closed room of any tier.
	var view = load("res://src/client/inventory_view.gd").new()
	var x: float = 1100.0

	for tier in [["thatch_wall_kit", "thatch_floor_kit", "floor_section_kit"], ["wall_section_kit", "wood_foundation_kit", "floor_section_kit"], ["log_wall_kit", "log_foundation_kit", "log_floor_kit"], ["stone_wall_kit", "brick_foundation_kit", "stone_floor_kit"], ["brick_wall_kit", "brick_foundation_kit", "brick_floor_kit"], ["engineered_wall_kit", "engineered_foundation_kit", "engineered_floor_kit"], ["fortified_wall_kit", "fortified_foundation_kit", "fortified_floor"]]:
		var before: Array = items._items.keys()
		room(x, tier[0], tier[1])

		for k in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
			place(tier[2], Vector3(x + k[0], top, 500.0 + k[1] * 1.9))

		var ids: Array = items._items.keys().filter(func(id): return not before.has(id))
		var light: int = 0

		for from in [Vector3(x, 11.9, 500.0), Vector3(x + 1.6, 10.5, 501.6), Vector3(x - 1.7, 12.4, 498.3)]:
			light += escapes(view, ids, from, 600)

		check(ids.size() == 13 and light == 0, "%s room: 13 pieces, no daylight through it (%d of 1800 rays got out)" % [tier[0], light])
		x += 20.0

	view.free()
	print("build holds test: %d failures" % failures)
	quit(1 if failures > 0 else 0)

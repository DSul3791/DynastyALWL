extends SceneTree

# Dug-out ground joined to nothing falls (Dave 5 Dec 2026, QA #46: "yes it needs to collapse if its not attached to the ground somewhere",
# R-WORLD-FLOATING-GROUND; ground_collapse.gd). A patch of ground dug out underneath and cut free all round falls after the dig that freed it;
# a hollow under ground still joined at one side (an overhang), a tunnel roof, a wide dug room's roof and a plain surface dig stay; ground not
# loaded holds up what reaches it. The server digs the piece away and lays its dirt in piles on the ground under it; a fire on it holds it.
#   godot --headless --path . --script res://src/worldgen/tools/test_ground_collapse.gd

const GroundCollapse := preload("res://src/stream/ground_collapse.gd")
const EditedGround := preload("res://src/stream/edited_ground.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

const SURFACE := 10.0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func flat(_x: float, _z: float) -> float:
	return SURFACE


# A 5 x 5 m hollow dug under the surface (the roof about 1 m thick), still joined to the ground all round.
func hollow() -> Array:
	var ops: Array = []

	for x in range(-2, 3):
		for z in range(-2, 3):
			ops.append([0, Vector3(x, 8.3, z), 0.9])

	return ops


# A trench cut down beside the hollow along one side (`side` 0..3: +x, -x, -z, +z), through the roof and into the hollow.
func cut(side: int) -> Array:
	var ops: Array = []

	for t in [-2.5, -1.5, -0.5, 0.5, 1.5, 2.5]:
		for y in [9.3, 8.3]:
			var at: Vector3 = [Vector3(2.8, y, t), Vector3(-2.8, y, t), Vector3(t, y, -2.8), Vector3(t, y, 2.8)][side]
			ops.append([0, at, 0.9])

	return ops


func _init() -> void:
	# The spans of a column, as the animals' ground reads them.
	check(EditedGround.column_spans(10.0, [[0, Vector3(0, 6, 0), 2.0]], 0.0, 0.0).size() == 2, "a tunnel under a column leaves two spans: the ground below and its roof")
	check(is_equal_approx(EditedGround.column_top(10.0, [[0, Vector3(0, 6, 0), 2.0]], 0.0, 0.0), 10.0), "the top is still the surface")

	check(GroundCollapse.floating(Vector3(0, 10, 0), 0.9, flat, [[0, Vector3(0, 10, 0), 0.9]]).is_empty(), "a plain dig at the surface frees nothing")
	check(GroundCollapse.floating(Vector3(0, 8.3, 0), 0.9, flat, hollow()).is_empty(), "a hollow dug under ground still joined all round frees nothing")
	var three: Array = hollow() + cut(0) + cut(1) + cut(2)
	check(GroundCollapse.floating(Vector3(0, 9.3, -2.8), 0.9, flat, three).is_empty(), "cut free on three sides it is an overhang: it stays up")
	var four: Array = three + cut(3)
	var pieces: Array = GroundCollapse.floating(Vector3(2.5, 9.3, 2.8), 0.9, flat, four)
	check(pieces.size() == 1, "cut free on the fourth side it hangs on nothing: one piece falls (%d)" % pieces.size())

	if pieces.size() == 1:
		var piece: Dictionary = pieces[0]
		check(float(piece["volume"]) > 10.0 and float(piece["volume"]) < 25.0, "the piece is the patch, about 5 x 5 m and 1 m thick (%.1f m3)" % float(piece["volume"]))
		check(absf((piece["centre"] as Vector3).x) < 0.6 and absf((piece["centre"] as Vector3).z) < 0.6 and (piece["centre"] as Vector3).y > 9.0, "its middle is the patch's middle (%s)" % str(piece["centre"]))
		var spheres: Array = GroundCollapse.cover(piece)
		check(spheres.size() <= GroundCollapse.MAX_SPHERES, "it is dug away in %d digs" % spheres.size())
		var after: Array = four.duplicate()

		for sp in spheres:
			after.append([0, sp[0], sp[1]])

		var left: int = 0

		for xi in range(-12, 13):
			for zi in range(-12, 13):
				for sp: Vector2 in EditedGround.column_spans(SURFACE, after, float(xi) * 0.2, float(zi) * 0.2):
					if not is_inf(sp.x) and sp.y - sp.x >= GroundCollapse.MIN_SPAN_M and sp.y > 8.9:
						left += 1

		check(left == 0, "nothing of it is left hanging (%d spans)" % left)
		check(GroundCollapse.floating(Vector3(2.5, 9.3, 2.8), 0.9, flat, after).is_empty(), "and nothing else hangs free after it")

	var tunnel: Array = []
	var room: Array = []

	for x in range(-8, 9):
		tunnel.append([0, Vector3(float(x) * 0.8, 7.0, 0.0), 0.9])

		for z in range(-8, 9):
			room.append([0, Vector3(float(x) * 0.8, 7.0, float(z) * 0.8), 0.9])

	check(GroundCollapse.floating(Vector3(0, 7, 0), 0.9, flat, tunnel).is_empty(), "a tunnel's roof stays up")
	check(GroundCollapse.floating(Vector3(0, 7, 0), 0.9, flat, room).is_empty(), "a wide dug room's roof stays up (no cave-ins)")
	var unloaded: Callable = func(x: float, _z: float) -> float: return NAN if x > 2.6 else SURFACE
	check(GroundCollapse.floating(Vector3(2.5, 9.3, 2.8), 0.9, unloaded, four).is_empty(), "ground not loaded beside it holds it up")

	# The server: the dig that frees the patch takes it away and lays its dirt on the ground under it.
	var dir: String = "user://test_ground_collapse"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var said: Array = []
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, t): said.append(t)
	items.ground_height = flat
	items.ground_material = func(_x, _z): return "loam"
	items.respawn_point = Vector3(500.0, 20.0, 500.0)
	items.setup(ItemTableScript.load_default(), dir)
	var edit_log: Array = four.duplicate()
	var dug: Array = []
	items.edits_near = func(_point, _radius): return edit_log.duplicate()
	items.dig_ground = func(centre, radius):
		edit_log.append([0, centre, radius])
		dug.append(centre)
		return true
	items.peer_connected_hello(1, "collapse-key-0001")
	items.report_position(1, Vector3(4.0, 7.5, 4.0))

	# A campfire standing on the patch holds it up.
	items._items[900100] = {"number": 0, "count": 1, "pos": Vector3(0.0, SURFACE, 0.0), "fire": {}}
	items._collapse_floating(1, Vector3(2.5, 9.3, 2.8), 0.9)
	check(dug.is_empty(), "a fire on it holds it up: nothing is dug")
	items._items.erase(900100)

	var before: Array = items._items.keys()
	items._collapse_floating(1, Vector3(2.5, 9.3, 2.8), 0.9)
	check(not dug.is_empty(), "with nothing on it, the patch is dug away (%d digs)" % dug.size())
	var piles: Array = []

	for id in items._items:
		if not before.has(id):
			piles.append(items._items[id])

	check(not piles.is_empty(), "its dirt lies in piles (%d)" % piles.size())
	check(piles.all(func(it): return float(it["pos"].y) < 8.9 and Vector2(it["pos"].x, it["pos"].z).length() < 2.5), "on the ground under where it hung, not in the air (%s)" % str(piles.map(func(it): return it["pos"])))
	check(said.has("The undercut ground falls in."), "the digger is told the ground fell in")
	check(float(items.vitals_of(1)["health"]) > 90.0, "nobody is hurt")
	dug.clear()
	items._collapse_floating(1, Vector3(2.5, 9.3, 2.8), 0.9)
	check(dug.is_empty(), "the next dig there finds nothing hanging")

	print("ground_collapse: %s" % ("PASS" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures > 0 else 0)

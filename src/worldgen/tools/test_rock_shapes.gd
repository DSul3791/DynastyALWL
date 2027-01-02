extends SceneTree

# Real rock shapes and colours (Dave 1 Jan 2027, /mnt/project-files/design/ROCK_SHAPES_PLAN.md; src/shared/rock_shape.gd, data/items/rock_shapes.json):
# eight shapes in four families picked from the rock's key, "ang", a crag's lean and the bedrock; tip, sink and colour from the key and the area;
# the shown top and buried depth the server reads are the ones the client draws and touches; the same key always gives the same rock; a river
# ore rock keeps its own look; a row without a shape keeps the old top rule.
#   godot --headless --path . --script res://src/worldgen/tools/test_rock_shapes.gd

const RockShape := preload("res://src/shared/rock_shape.gd")
const BoulderWear := preload("res://src/shared/boulder_wear.gd")
const BoulderFall := preload("res://src/shared/boulder_fall.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func check_has(ok: bool, what: String) -> bool:
	check(ok, what)
	return ok


func _init() -> void:
	# The table.
	var table: Array = RockShape.shapes()
	check(table.size() == RockShape.SHAPES.size(), "the table holds the %d shapes (%d)" % [RockShape.SHAPES.size(), table.size()])
	var table_ok: bool = true

	for n in table.size():
		var entry_row: Dictionary = table[n]
		var reach: float = 0.0
		var low: float = INF
		var count: int = 0

		for hull in entry_row["hulls"]:
			count += (hull as PackedVector3Array).size()

			for p in (hull as PackedVector3Array):
				reach = maxf(reach, maxf(absf(p.x), absf(p.z)))
				low = minf(low, p.y)

		var tris: int = int((entry_row["far"] as PackedVector3Array).size() / 3.0)
		var ok: bool = entry_row["name"] == RockShape.SHAPES[n] and count >= 8 and count <= 48 and absf(reach - 1.0) < 0.05 and absf(low) < 0.05 and tris >= 60 and tris <= 200

		if not ok:
			print("  shape %d %s: hull points %d, half-width %.3f, underside %.3f, far faces %d" % [n, entry_row["name"], count, reach, low, tris])

		table_ok = table_ok and ok

	check(table_ok, "each shape: its name, a hull of 8 to 48 points, half-width 1 across its footprint, underside at 0, a far version of 60 to 200 faces")

	# fit() reads only the points that can be the top, bottom or a foot region's lowest (slow-fit fix 2 Jan 2027): every result is the same number
	# as the full read it replaced (_ref_fit below, the code before the fix), for every shape, over tips past the largest used.
	var fit_same: int = 0
	var fit_runs: int = 0

	for n in 4000:
		var fit_shape: int = n % RockShape.SHAPES.size()
		var most: float = 40.0 if n % 5 == 0 else float(RockShape.TIP_MOST[RockShape.family_of(fit_shape)])
		var fit_tip: Array = [snappedf((RockShape.unit(n, "tx") * 2.0 - 1.0) * most, 0.1), snappedf((RockShape.unit(n, "tz") * 2.0 - 1.0) * most, 0.1)]
		var fit_sink: float = snappedf(lerpf(0.1, 0.4, RockShape.unit(n, "sk")), 0.01)
		var fit_target: float = lerpf(0.05, 2.5, RockShape.unit(n, "tg"))
		var fast: Array = RockShape.fit(fit_shape, fit_tip, fit_sink, fit_target)
		var full: Array = _ref_fit(fit_shape, fit_tip, fit_sink, fit_target)
		fit_runs += 1

		if fast == full:
			fit_same += 1
		elif fit_runs - fit_same <= 3:
			print("  fit differs: shape %d tip %s sink %.2f target %.4f: %s, full read %s" % [fit_shape, str(fit_tip), fit_sink, fit_target, str(fast), str(full)])

	check(fit_same == fit_runs, "fit gives the same stretch, top, depth and squeeze as the full read (%d of %d)" % [fit_same, fit_runs])
	# Cost of one rock's look (the server stamps every rock as a cell lays out): printed for the lane record, no limit here (test_rock_fields has it).
	var look_from: int = Time.get_ticks_usec()

	for n in 2000:
		RockShape.look(1000 + n, RockShape.unit(n, "ang"), n % 7 == 0, "sandstone" if n % 2 == 0 else "granite", lerpf(0.2, 3.0, RockShape.unit(n, "r")), Vector3(float(n), 0.0, 0.0))

	var look_us: float = float(Time.get_ticks_usec() - look_from) / 2000.0
	var ref_from: int = Time.get_ticks_usec()

	for n in 500:
		_ref_fit(n % 8, [snappedf((RockShape.unit(n, "tx") * 2.0 - 1.0) * 10.0, 0.1), 0.0], 0.25, lerpf(0.2, 1.5, RockShape.unit(n, "tg")))

	print("rock_shapes: look %.1f us a rock; the full-read fit alone %.1f us" % [look_us, float(Time.get_ticks_usec() - ref_from) / 500.0])

	# The same key gives the same rock, every time.
	var same: bool = true

	for k in 200:
		var a: Dictionary = RockShape.look(k * 7919, 0.5, false, "granite", 1.0, Vector3(k * 13.0, 0.0, k * 7.0))
		var b: Dictionary = RockShape.look(k * 7919, 0.5, false, "granite", 1.0, Vector3(k * 13.0, 0.0, k * 7.0))
		same = same and a == b

	check(same, "the same key, place and bedrock give the same shape, tip, sink, stretch, top and colour (every player sees the same rock)")

	# Families.
	var river: bool = true
	var crag: bool = true
	var block: bool = true
	var giants: bool = true
	var slabs: int = 0

	for k in 400:
		river = river and RockShape.family_of(RockShape.pick_shape(k, 0.1, false, "granite", 0.6)) == RockShape.RIVER
		crag = crag and RockShape.family_of(RockShape.pick_shape(k, 0.9, false, "granite", 0.6)) == RockShape.CRAG and RockShape.family_of(RockShape.pick_shape(k, 0.5, true, "shale", 0.6)) == RockShape.CRAG
		block = block and RockShape.family_of(RockShape.pick_shape(k, 0.5, false, "granite", 0.6)) == RockShape.BLOCK
		giants = giants and RockShape.pick_shape(k, 0.5, false, "granite", 2.5) % 2 == 0 and RockShape.pick_shape(k, 0.9, false, "granite", 2.5) % 2 == 0
		slabs += int(RockShape.family_of(RockShape.pick_shape(k, 0.5, false, "limestone", 0.6)) == RockShape.SLAB)

	check(river, "a water-worn rock (\"ang\" under 0.35) is a river rock")
	check(crag, "a freshly broken rock (\"ang\" 0.7 and up) or a leaning crag is a crag")
	check(block, "a mid rock on granite is a blocky boulder")
	check(slabs > 200 and slabs < 280, "about 60%% of mid rocks on bedded rock lie as slabs (%d of 400)" % slabs)
	check(giants, "a rock 4 m across and over is variant A: landmarks stand out")
	var both: Dictionary = {}

	for k in 400:
		both[RockShape.pick_shape(k, 0.5, false, "granite", 0.6)] = true

	check(both.size() == 2, "small and mid rocks use both variants")

	# Tip and sink.
	var tips_ok: bool = true
	var sink_ok: bool = true

	for k in 300:
		for ang in [0.1, 0.5, 0.9]:
			for rock in ["granite", "limestone"]:
				for r in [0.3, 1.0, 2.2]:
					var look: Dictionary = RockShape.look(k, ang, false, rock, r, Vector3(k, 0.0, k))
					var family: int = RockShape.family_of(int(look["sh"]))
					var most: float = float(RockShape.TIP_MOST[family])
					tips_ok = tips_ok and absf(float(look["tp"][0])) <= most + 0.05 and absf(float(look["tp"][1])) <= most + 0.05
					var band: Array = RockShape.SMALL_SINK if r < RockShape.SMALL_R and family != RockShape.RIVER else RockShape.SINK[family]
					sink_ok = sink_ok and float(look["sk"]) >= float(band[0]) - 0.005 and float(look["sk"]) <= float(band[1]) + 0.005

	check(tips_ok, "tips stay in their family's range (river 8, block 15, slab 10 degrees; a crag none: it keeps its slope lean)")
	check(sink_ok, "sink stays in range: river rocks 20-35%, small rocks 10-20%, others 10-40% of their height")

	# Shown height: the size rule times the family's factor, unless the stretch limit holds it.
	var fit_ok: bool = true
	var blocks_exact: int = 0
	var blocks: int = 0

	for k in 300:
		for ang in [0.1, 0.5, 0.9]:
			var r: float = 0.3 + float(k % 10) * 0.25
			var look: Dictionary = RockShape.look(k, ang, false, "granite", r, Vector3(k, 0.0, k))
			var family: int = RockShape.family_of(int(look["sh"]))
			var target: float = RockShape.TOP_SHARE * BoulderWear.tall_of(r) * float(RockShape.FACTOR[family])
			var v: float = float(look["v"])
			var at_limit: bool = absf(v - (1.0 - RockShape.STRETCH_MOST)) < 0.001 or absf(v - (1.0 + RockShape.STRETCH_MOST)) < 0.001
			fit_ok = fit_ok and (absf(float(look["ts"]) - target) < 0.01 or at_limit)

			if family == RockShape.BLOCK:
				blocks += 1
				blocks_exact += int(absf(float(look["ts"]) - target) < 0.01)

	check(fit_ok, "each rock's shown top is the size rule x its family's factor, or its stretch is at the 30% limit")
	check(blocks > 0 and blocks_exact * 10 >= blocks * 6, "most blocky boulders meet today's height rule exactly (%d of %d; a deep-sunk one stops at the stretch limit, a little lower)" % [blocks_exact, blocks])

	# The drawn shape's top and underside are what the row says, whole and worn.
	var place_ok: bool = true
	var touch_ok: bool = true

	for k in 200:
		var r: float = 0.4 + float(k % 8) * 0.3
		var look: Dictionary = RockShape.look(k * 31, [0.1, 0.5, 0.9][k % 3], false, ["granite", "shale", "limestone"][k % 3], r, Vector3(k, 0.0, -k))

		for share in [1.0, 0.6, 0.2]:
			var now: float = r * share
			var xf: Transform3D = RockShape.lump_xf(look, now)
			var top: float = -INF
			var bottom: float = INF

			for hull in RockShape.shapes()[int(look["sh"])]["hulls"]:
				for p in (hull as PackedVector3Array):
					var y: float = (xf * p).y
					top = maxf(top, y)
					bottom = minf(bottom, y)

			place_ok = place_ok and absf(top - float(look["ts"]) * now) < 0.002 * maxf(now, 1.0) and absf(bottom + float(look["fs"]) * now) < 0.002 * maxf(now, 1.0)

		var faces: PackedVector3Array = RockShape.touch_faces(look, r)
		var face_top: float = -INF

		for p in faces:
			face_top = maxf(face_top, p.y)

		touch_ok = touch_ok and face_top <= (float(look["ts"]) + 0.04) * r and face_top >= (float(look["ts"]) - 0.08) * r

	check(place_ok, "drawn top = ts x radius now and underside = fs x radius now, whole and worn to 60% and 20% (server and client read the same)")
	check(touch_ok, "what a player touches (the far version) tops out at the drawn top, within 4-8% of the radius")

	# Colours.
	check(RockShape.pick_colour("limestone", Vector3(10, 0, 10)) == RockShape.PALE_LIMESTONE and RockShape.pick_colour("shale", Vector3(10, 0, 10)) == RockShape.DARK_GREY and RockShape.pick_colour("", Vector3(10, 0, 10)) == RockShape.LIGHT_GREY, "limestone is pale, shale dark grey, unknown bedrock light grey")
	var red_granite: bool = false
	var sediment: Dictionary = {}

	for k in 200:
		red_granite = red_granite or RockShape.pick_colour("granite", Vector3(k * 300.0, 0.0, k * 170.0)) == RockShape.RED_SANDSTONE
		sediment[RockShape.pick_colour("sediment", Vector3(k * 300.0, 0.0, k * 170.0))] = true

	check(not red_granite, "red sandstone never shows on granite")
	check(sediment.size() == 2 and sediment.has(RockShape.BROWN_GREY) and sediment.has(RockShape.RED_SANDSTONE), "sediment areas are brown-grey or red sandstone")
	check(RockShape.pick_colour("granite", Vector3(5, 0, 5)) == RockShape.pick_colour("granite", Vector3(250, 0, 250)), "one area (256 m) keeps one colour for its bedrock")

	# The server stamps its rows and reads the top from them.
	var dir: String = "user://test_rock_shapes"
	DirAccess.make_dir_recursive_absolute(dir)
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 11.5
	items.respawn_point = Vector3(5000.0, 20.0, 5000.0)
	items.setup(ItemTableScript.load_default(), dir)
	items.rock_near = func(_p): return "limestone"
	var row: Dictionary = {"radius": 1.2, "yaw": 30.0, "ang": 0.5}
	items._rock_stamp(row, 987654, Vector3(40.0, 11.5, 40.0))
	check(row.has("sh") and row.has("ts") and row.has("fs") and int(row["st"]) == RockShape.PALE_LIMESTONE, "the server gives a rock row its shape, top, foot and colour (limestone: pale)")
	check(is_equal_approx(items._rock_share_of(row, 1.2), float(row["ts"])) and is_equal_approx(items._rock_foot_share(row, 1.2), float(row["fs"])), "the server's top and foot of a shaped rock are its stamped ones")
	var copper: Dictionary = {"radius": 0.6, "yaw": 0.0, "ang": 0.2, "ore": "copper"}
	items._rock_stamp(copper, 5, Vector3(0.0, 11.5, 0.0))
	check(not copper.has("sh"), "a river copper rock keeps its own look (never stamped)")
	var vein: Dictionary = {"radius": 0.9, "yaw": 0.0, "ang": 0.5, "ore": "copper", "vein": 1}
	items._rock_stamp(vein, 6, Vector3(0.0, 11.5, 0.0))
	check(vein.has("sh"), "a rock by a vein is stone with ore lines: it takes a shape")
	var plain: Dictionary = {"radius": 1.0}
	check(is_equal_approx(items._rock_share_of(plain, 1.0), items._rock_top_share(1.0)), "a row without a shape keeps the old top rule")
	# A rock dug under comes down: a body on a crag's shoulder, under its peak, rides it down; a body under it is crushed (review 1 Jan 2027).
	var crag_fit: Array = RockShape.fit(RockShape.CRAG, [0.0, 0.0], 0.2, 0.98)
	var crag_row: Dictionary = {"radius": 1.5, "sh": RockShape.CRAG, "tp": [0.0, 0.0], "v": crag_fit[0], "ts": crag_fit[1], "fs": crag_fit[2], "hk": crag_fit[3], "yaw": 0.0}
	var fall_from: Vector3 = Vector3(0.0, 11.5, 0.0)
	var fall_to: Vector3 = Vector3(0.0, 9.5, 0.0)
	var shoulder: float = NAN
	var out_m: float = 0.0

	for step in range(4, 14):   # the first point out from the middle well under the peak
		var at_top: float = RockShape.top_at(crag_row, 1.5, Vector2(step * 0.1, 0.0))

		if not is_nan(at_top) and float(crag_row["ts"]) * 1.5 - at_top > 0.3:
			shoulder = at_top
			out_m = step * 0.1
			break


	if check_has(not is_nan(shoulder), "a crag has a shoulder over 0.3 m under its peak (the case the old rule crushed)"):
		var on: Vector3 = Vector3(out_m, 11.5 + shoulder, 0.0)
		check(BoulderFall.hit(1.5, fall_from, fall_to, items._fall_share(crag_row, 1.5, fall_from, on, float(crag_row["ts"])), on) == BoulderFall.NONE, "a body on a crag's shoulder (%.2f m under its peak) rides it down" % (float(crag_row["ts"]) * 1.5 - shoulder))

	var under: Vector3 = Vector3(0.2, 9.6, 0.0)
	check(BoulderFall.hit(1.5, fall_from, fall_to, items._fall_share(crag_row, 1.5, fall_from, under, float(crag_row["ts"])), under) == BoulderFall.CRUSHED, "a body under a shaped rock is crushed")

	var again: Dictionary = {"radius": 1.2, "yaw": 30.0, "ang": 0.5}
	items._rock_stamp(again, 987654, Vector3(40.0, 11.5, 40.0))
	check(again == row, "laid again (a restart) the rock gets the same values: nothing to save")

	# Touch faces face out (review 1 Jan 2027: inside out, a player fell through), every shape keeps inside its radius over the ground, and
	# the server's drop top over a shaped rock is the touched top.
	var wound_ok: bool = true
	var inside_ok: bool = true

	for k in 40:
		var look2: Dictionary = RockShape.look(k * 7919 + 3, 0.1 + float(k % 9) * 0.1, k % 3 == 0, "granite" if k % 2 == 0 else "sandstone", 0.4 + float(k % 7) * 0.5, Vector3(k * 50.0, 0.0, k * 31.0))
		var faces2: PackedVector3Array = RockShape.touch_faces(look2, 1.0)
		var vol: float = 0.0

		for j in range(0, faces2.size() - 2, 3):
			vol += faces2[j].dot(faces2[j + 1].cross(faces2[j + 2]))

		wound_ok = wound_ok and vol < 0.0   # clockwise from outside (Godot's front face)

		for p in faces2:
			if p.y > 0.02:
				inside_ok = inside_ok and Vector2(p.x, p.z).length() <= 1.03

	check(wound_ok, "touch faces wind clockwise from outside (Godot's solid side): 40 rocks")
	var buried_ok: bool = true

	for k in 200:
		var look3: Dictionary = RockShape.look(k * 104729 + 17, float(k % 10) * 0.1, k % 5 == 0, "shale" if k % 2 == 0 else "granite", 0.3 + float(k % 9) * 0.4, Vector3(k * 20.0, 0.0, k * 13.0))

		if RockShape.family_of(int(look3["sh"])) == RockShape.RIVER:
			continue   # round underneath: its sides curve up off the ground

		var xf3: Transform3D = RockShape.lump_xf(look3, 1.0)
		var lows: Dictionary = {}

		for hull in RockShape.shapes()[int(look3["sh"])]["hulls"]:
			for p in (hull as PackedVector3Array):
				if absf(p.x) > RockShape.CORNER and absf(p.z) > RockShape.CORNER:   # the footprint's four corners, through the drawn place (lump_xf)
					var corner: int = (0 if p.x > 0.0 else 1) + (0 if p.z > 0.0 else 2)
					lows[corner] = minf(float(lows.get(corner, INF)), (xf3 * p).y)

		for corner in lows:
			buried_ok = buried_ok and float(lows[corner]) <= 0.01

	check(buried_ok, "every block, crag and slab has each corner of its foot at or under the ground, tipped or not (no daylight under a raised side): 200 rocks")
	check(inside_ok, "every part over the ground keeps inside the rock's radius, tipped or not (NPC paths and spacing take a rock as its circle)")
	var flat_fit: Array = RockShape.fit(RockShape.BLOCK, [0.0, 0.0], 0.2, 0.7)
	var flat: Dictionary = {"sh": RockShape.BLOCK, "tp": [0.0, 0.0], "v": flat_fit[0], "ts": flat_fit[1], "fs": flat_fit[2], "hk": flat_fit[3], "yaw": 0.0}
	var centre_top: float = RockShape.top_at(flat, 1.0, Vector2.ZERO)
	check(not is_nan(centre_top) and absf(centre_top - float(flat["ts"])) <= 0.08, "the server reads a shaped rock's top at its centre as its drawn top")
	check(is_nan(RockShape.top_at(flat, 1.0, Vector2(1.5, 0.0))), "the server finds no rock top past its radius")

	# The client draws a stamped row: the far version as its collider, top at ts x radius, the stone colour set.
	var view = load("res://src/client/inventory_view.gd").new()
	var holder: Node3D = Node3D.new()
	view._root = holder
	view._queue_rock_hulls()
	var extra: Dictionary = {"radius": 1.2, "yaw": 30.0, "total": int(row.get("total", 40)), "ang": 0.5}
	extra.merge(RockShape.look(987654, 0.5, false, "limestone", 1.2, Vector3(40.0, 11.5, 40.0)))
	view._show_boulder(4243, [4243, 0, int(extra["total"]), Vector3(40.0, 11.5, 40.0), view.BOULDER_STATE, extra])
	var entry: Dictionary = view._boulders[4243]
	var view_text: String = FileAccess.get_file_as_string("res://src/client/inventory_view.gd")
	var rock_mat = entry.get("material")
	check(rock_mat is ShaderMaterial and not (rock_mat as ShaderMaterial).shader.code.contains("#") and (rock_mat as ShaderMaterial).shader.code.contains("lump_stone"), "the rock shader holds the stone colour and no # (a shader takes only // comments)")
	check(view_text.contains("lump_stone : instance_index(2)") and view_text.contains("crack : instance_index(0)") and view_text.contains("crack_scale : instance_index(1)"), "the stone colour and the crack overlay keep their own instance slots (one lump carries both materials)")
	var touch = (entry["shape"] as CollisionShape3D).shape
	check(touch is ConcavePolygonShape3D, "the client's collider for a shaped rock is its far version (concave: no air under ledges)")
	var drawn: Transform3D = (entry["lump"] as MeshInstance3D).transform
	check(is_equal_approx(drawn.origin.y, RockShape.lump_xf(extra, 1.2).origin.y), "the client places the drawn rock by the shared rule (top = ts x radius)")
	check(view._rock_lump_xf(entry).is_equal_approx(RockShape.lump_xf(extra, 1.2)), "the block refill's place (worked out once at radius 1) is the shared rule's")

	if touch is ConcavePolygonShape3D:
		var top_y: float = -INF

		for p in (touch as ConcavePolygonShape3D).get_faces():
			top_y = maxf(top_y, p.y)

		check(absf(top_y - float(extra["ts"]) * 1.2) <= 0.1, "the client collider's top is the server's top (ts x radius)")

	# The block's MultiMesh draws a whole shaped rock with its stone colour as custom data (how most rocks are drawn). A headless run has the
	# dummy renderer, which keeps no per-instance data (Lane B 2 Jan 2027: every read gave 0): there the test checks the colour the refill hands
	# the MultiMesh (_rock_put's place map) and that the MultiMesh takes custom data; the values are read back only where the renderer keeps them.
	var cell_of: Vector2i = view._rock_cell_of(entry)
	var rock_block: Vector2i = view._rock_block_of(cell_of)
	view._rock_refill(rock_block)
	var want: Color = entry["colour"]
	var probe: MultiMesh = MultiMesh.new()
	probe.transform_format = MultiMesh.TRANSFORM_3D
	probe.use_custom_data = true
	probe.instance_count = 1
	probe.set_instance_custom_data(0, want)
	var back: Color = probe.get_instance_custom_data(0)
	var keeps: bool = absf(back.r - want.r) < 0.01 and absf(back.g - want.g) < 0.01 and absf(back.b - want.b) < 0.01   # the read-back test below
	var takes: bool = false
	var coloured: bool = false

	for node in view._rock_draws.get(rock_block, []):
		var multi: MultiMesh = (node as MultiMeshInstance3D).multimesh

		if multi.use_custom_data:
			takes = true

			for n in multi.instance_count:
				var got: Color = multi.get_instance_custom_data(n)
				coloured = coloured or (got.a > 0.5 and absf(got.r - want.r) < 0.01 and absf(got.g - want.g) < 0.01 and absf(got.b - want.b) < 0.01)

	var groups: Dictionary = {}
	view._rock_put(groups, entry["far"], entry["material"], false, view.ROCK_DRAW_M, 0.0, Transform3D(), Color(0, 0, 0, 0))   # a rock with no stone colour first
	view._rock_put(groups, entry["far"], entry["material"], false, view.ROCK_DRAW_M, 0.0, Transform3D(), want)
	var put: Dictionary = (groups.values()[0] as Array)[6]
	check(put.size() == 1 and put.has(1) and (put[1] as Color).is_equal_approx(want), "the refill keeps each shaped rock's stone colour by its own place in the MultiMesh (%s)" % str(put))
	check(takes and (coloured or not keeps), "the rock_block's MultiMesh carries the whole shaped rock's stone colour (custom data; values read back %s)" % ("yes" if keeps else "no: dummy renderer"))

	# Low draws a shaped rock's far version on the near blocks and its low version (about half the faces) past them (Lane A 2 Jan 2027: +1.0 ms).
	var low_mesh: ArrayMesh = RockShape.low_mesh(int(extra["sh"]))
	check(low_mesh.get_faces().size() > 0 and low_mesh.get_faces().size() * 10 <= RockShape.far_mesh(int(extra["sh"])).get_faces().size() * 6, "a shape's low version has at most 60% of the far version's faces")
	view._rock_low = true
	view._rock_refill(rock_block)
	var low_far: bool = false
	var low_low: bool = false

	for node in view._rock_draws.get(rock_block, []):
		var drawn_node: MultiMeshInstance3D = node as MultiMeshInstance3D
		low_far = low_far or (drawn_node.multimesh.mesh == entry["far"] and drawn_node.visibility_range_begin == 0.0)
		low_low = low_low or (drawn_node.multimesh.mesh == low_mesh and drawn_node.visibility_range_begin > 0.0 and drawn_node.multimesh.use_custom_data)

	check(low_far and low_low, "on Low a shaped rock draws its far version near and its low version, with its stone colour, past it")
	var small_extra: Dictionary = extra.duplicate(true)
	small_extra["radius"] = 0.5   # under ROCK_LOW_SMALL_R: its low version reaches less far than the big rock's
	view._show_boulder(4244, [4244, 0, int(small_extra["total"]), Vector3(41.0, 11.5, 44.0), view.BOULDER_STATE, small_extra])
	view._rock_refill(rock_block)
	var far_counts: Array = []
	var low_counts: Array = []

	for node in view._rock_draws.get(rock_block, []):
		var pair_node: MultiMeshInstance3D = node as MultiMeshInstance3D

		if pair_node.multimesh.mesh == entry["far"]:
			far_counts.append(pair_node.multimesh.instance_count)
		elif pair_node.multimesh.mesh == low_mesh:
			low_counts.append(pair_node.multimesh.instance_count)

	far_counts.sort()
	low_counts.sort()
	check(far_counts.size() == 2 and far_counts == low_counts, "on Low a small and a big rock each keep their near and far groups in step (far %s, low %s)" % [str(far_counts), str(low_counts)])

	holder.free()
	view.free()

	print("test_rock_shapes: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The fit before the slow-fit fix (2 Jan 2027), kept whole as the reference: every hull point read at every step.
func _ref_tipped(shape: int, tip: Array) -> Array:
	var table: Array = RockShape.shapes()
	var out: Array = []

	if shape < 0 or shape >= table.size():
		return out

	var turn: Basis = RockShape.tip_basis(tip)
	var flat_foot: bool = RockShape.family_of(shape) != RockShape.RIVER

	for hull in table[shape]["hulls"]:
		for p in (hull as PackedVector3Array):
			var regions: Array = []
			var side: int = (0 if p.x >= 0.0 else 1) + (0 if p.z >= 0.0 else 2)

			if flat_foot and Vector2(p.x, p.z).length() > RockShape.RING:
				regions.append(side)

			if flat_foot and absf(p.x) > RockShape.CORNER and absf(p.z) > RockShape.CORNER:
				regions.append(4 + side)

			out.append([turn * Vector3(p.x, 0.0, p.z), turn * Vector3(0.0, p.y, 0.0), regions])

	return out


func _ref_span_of(points: Array, v: float) -> Vector2:
	var top: float = -INF
	var bottom: float = INF

	for q in points:
		var y: float = (q[0] as Vector3).y + v * (q[1] as Vector3).y
		top = maxf(top, y)
		bottom = minf(bottom, y)

	return Vector2(top, bottom) if not points.is_empty() else Vector2(1.0, 0.0)


func _ref_depth_of(points: Array, v: float, sink: float, s: Vector2) -> float:
	var lows: Array = [INF, INF, INF, INF, INF, INF, INF, INF]

	for q in points:
		for region in (q[2] as Array):
			lows[region] = minf(lows[region], (q[0] as Vector3).y + v * (q[1] as Vector3).y)

	var foot: float = s.y

	for low in lows:
		if low < INF:
			foot = maxf(foot, low)

	return maxf((s.x - s.y) * sink, foot - s.y)


func _ref_shown_of(points: Array, v: float, sink: float) -> float:
	var s: Vector2 = _ref_span_of(points, v)
	return s.x - s.y - _ref_depth_of(points, v, sink, s)


func _ref_fit(shape: int, tip: Array, sink: float, target: float) -> Array:
	var points: Array = _ref_tipped(shape, tip)
	var lo: float = 1.0 - RockShape.STRETCH_MOST
	var hi: float = 1.0 + RockShape.STRETCH_MOST
	var v: float = 1.0

	if _ref_shown_of(points, lo, sink) >= target:
		v = lo
	elif _ref_shown_of(points, hi, sink) <= target:
		v = hi
	else:
		for _n in 16:
			v = (lo + hi) * 0.5

			if _ref_shown_of(points, v, sink) < target:
				lo = v
			else:
				hi = v

	var s: Vector2 = _ref_span_of(points, v)
	var tall: float = s.x - s.y
	var depth: float = _ref_depth_of(points, v, sink, s)
	var shown: float = tall - depth
	var reach: float = 0.0
	var turn: Basis = RockShape.tip_basis(tip)
	var corners: PackedVector3Array = RockShape.shapes()[shape]["far_pts"] if not points.is_empty() else PackedVector3Array()

	for q in points:
		var at: Vector3 = (q[0] as Vector3) + v * (q[1] as Vector3)

		if at.y - s.x + shown > 0.0:
			reach = maxf(reach, Vector2(at.x, at.z).length())

	for p in corners:
		var at: Vector3 = turn * Vector3(p.x, p.y * v, p.z)

		if at.y - s.x + shown > 0.0:
			reach = maxf(reach, Vector2(at.x, at.z).length())

	return [snappedf(v, 0.0001), snappedf(shown, 0.0001), snappedf(depth, 0.0001), snappedf(minf(1.0, 1.0 / maxf(reach, 0.01)), 0.0001)]

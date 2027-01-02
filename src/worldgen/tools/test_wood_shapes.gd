extends SceneTree

# Wood shapes, group (a): the stump and the root base (Dave 1 Jan 2027 "yes build the wood shapes"; world-looks/wood/WOOD_SHAPES_PLAN.md).
# Checks the stump mesh (cap on its own top ring, front faces outward, triangle budget) and prints the near-model bark triangles of the
# trees that draw a root base. The root base stays below 1.0 m, where TreeTrunks.measure reads the trunk width for collision.
#   godot --headless --path . --script res://src/worldgen/tools/test_wood_shapes.gd

const TreeBuilder := preload("res://src/flora/tree_builder.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


func _init() -> void:
	for r in [0.1, 0.3, 0.6]:
		var h: float = maxf(r * 1.2, 0.5)
		var parts: Array = TreeBuilder.stump_surfaces(r, h, 3)
		var side: Array = parts[0]
		var cap: Array = parts[1]
		var sv: PackedVector3Array = side[Mesh.ARRAY_VERTEX]
		var si: PackedInt32Array = side[Mesh.ARRAY_INDEX]
		var cv: PackedVector3Array = cap[Mesh.ARRAY_VERTEX]
		var ci: PackedInt32Array = cap[Mesh.ARRAY_INDEX]
		@warning_ignore("integer_division")
		var tris: int = (si.size() + ci.size()) / 3
		_check(tris <= 400, "stump r %.1f: %d triangles (budget 400; the old cylinder, disc and five boxes were about 700)" % [r, tris])
		# The cap's rim is the side's top ring, point for point.
		var top_first: int = sv.size() - (TreeBuilder.STUMP_SEGS + 1)
		var rim_ok: bool = true

		for q in range(TreeBuilder.STUMP_SEGS):
			rim_ok = rim_ok and cv[1 + q].is_equal_approx(sv[top_first + q])

		_check(rim_ok, "stump r %.1f: the cut face sits on the side's own top ring (no gap, no flange)" % r)
		_check(absf(cv[0].y - h) < 0.001, "stump r %.1f: the cut is at the stump height" % r)
		# Godot's front face is clockwise: the winding's cross product points into the wood.
		var inward: int = 0

		for t in range(0, si.size(), 3):
			var a: Vector3 = sv[si[t]]
			var b: Vector3 = sv[si[t + 1]]
			var c: Vector3 = sv[si[t + 2]]
			var mid: Vector3 = (a + b + c) / 3.0
			inward += 1 if (b - a).cross(c - a).dot(Vector3(mid.x, 0.0, mid.z)) < 0.0 else 0

		@warning_ignore("integer_division")
		var side_tris: int = si.size() / 3
		_check(inward * 10 >= side_tris * 9, "stump r %.1f: the side faces outward (%d of %d)" % [r, inward, side_tris])
		var down: bool = true

		for t in range(0, ci.size(), 3):
			down = down and (cv[ci[t + 1]] - cv[ci[t]]).cross(cv[ci[t + 2]] - cv[ci[t]]).dot(Vector3.UP) < 0.0

		_check(down, "stump r %.1f: the cut face faces up" % r)
		var widest: float = 0.0

		for p in sv:
			if p.y <= 0.05:
				widest = maxf(widest, Vector2(p.x, p.z).length())

		_check(r < 0.15 or widest > r * 1.4, "stump r %.1f: buttress roots spread at the ground (%.2f m against %.2f)" % [r, widest, r])

	_check(TreeBuilder.ROOT_BASE_TOP_M < 1.0, "the root base stays below 1.0 m (TreeTrunks.measure height; run test_tree_trunks for the widths)")
	var rows: Dictionary = {}

	for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json")).get("entries", []):
		rows[str(row.get("name", ""))] = row

	var plain: StandardMaterial3D = StandardMaterial3D.new()
	var bark: StandardMaterial3D = StandardMaterial3D.new()
	bark.resource_name = "bark"
	var mats: Dictionary = {"bark": bark, "smooth_bark": bark, "broad": plain, "conifer": plain, "oak": plain, "twig": plain, "palm": plain, "birch_bark": plain}

	for name in ["oak", "beech", "scots_pine", "spruce"]:
		var row: Dictionary = rows.get(name, {})

		if row.is_empty():
			print("COUNT %s: no row" % name)
			continue

		var counts: Array = []

		for low in [false, true]:   # Low (TreeBuilder.low_wood) draws the root pipes from before the wood shapes
			TreeBuilder.low_wood = low
			var total: int = 0

			for v in range(4):
				var mesh: ArrayMesh = TreeBuilder.build(row, float(row["height_m"][1]), v, false, mats, "summer", false, false, 1.0)

				for s in range(mesh.get_surface_count()):
					if mesh.surface_get_material(s) == bark:
						@warning_ignore("integer_division")
						total += (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3

			counts.append(total)

		TreeBuilder.low_wood = false
		print("COUNT %s near bark triangles, sum of 4 variants: %d (Low: %d, the base count)" % [name, counts[0], counts[1]])
		_check(counts[0] > 0, "%s builds" % name)
		_check(counts[1] < counts[0], "%s at Low draws the old root pipes (fewer triangles: %d < %d)" % [name, counts[1], counts[0]])

	print("test_wood_shapes: %d failures" % _failures)
	quit(1 if _failures > 0 else 0)

extends SceneTree

# Fruit and berry shapes (world looks fruit pass, coordinator 1 Jan 2027): real-size fruit on stalks, not `_bead` diamonds. Checks the triangle budget
# (a fruit tree near 5,000 fruit triangles or fewer), that the picked share still thins the fruit, that the stalks keep their colour under the Night
# plum's fruit_color, and that the middle model of a berry bush draws a few beads (cheap, but the colour still shows).
#   godot --headless --path . --script res://src/worldgen/tools/test_fruit_shapes.gd

const TreeBuilder := preload("res://src/flora/tree_builder.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


# [triangles, arrays] of the surface whose material is named `want`, or [0, []].
func _surface(mesh: ArrayMesh, want: String) -> Array:
	for s in range(mesh.get_surface_count()):
		var mat: Material = mesh.surface_get_material(s)

		if mat != null and mat.resource_name == want:
			var arrays: Array = mesh.surface_get_arrays(s)
			@warning_ignore("integer_division")
			return [(arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, arrays]

	return [0, []]


func _init() -> void:
	var rows: Dictionary = {}

	for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json")).get("entries", []):
		rows[str(row.get("name", ""))] = row

	var plain: StandardMaterial3D = StandardMaterial3D.new()
	var fruit: StandardMaterial3D = StandardMaterial3D.new()
	fruit.resource_name = "fruit"
	var berry: StandardMaterial3D = StandardMaterial3D.new()
	berry.resource_name = "berry"
	var mats: Dictionary = {"bark": plain, "broad": plain, "fruit": fruit, "berry": berry}

	# Fruit trees: the fruit on its own surface, under the budget, at the tallest height and every variant checked.
	for tree in ["sour_cherry", "wild_cherry", "pear_summer", "night_plum", "plum"]:
		var row: Dictionary = rows.get(tree, {})
		_check(not row.is_empty(), "%s row found" % tree)

		if row.is_empty():
			continue

		var most: int = 0

		for v in range(4):
			var mesh: ArrayMesh = TreeBuilder.build(row, float(row["height_m"][1]), v, false, mats, "summer", false, false, 1.0)
			most = maxi(most, int(_surface(mesh, "fruit")[0]))

		print("%s: most fruit triangles %d" % [tree, most])
		_check(most > 200, "%s carries fruit in summer" % tree)
		_check(most <= 5200, "%s fruit stays near 5,000 triangles or fewer (%d)" % [tree, most])

	# The picked share still thins the fruit (whole buds with their stalks drop).
	var cherry: Dictionary = rows["sour_cherry"]
	var full: int = int(_surface(TreeBuilder.build(cherry, 8.0, 0, false, mats, "summer", false, false, 1.0), "fruit")[0])
	var third: int = int(_surface(TreeBuilder.build(cherry, 8.0, 0, false, mats, "summer", false, false, 0.33), "fruit")[0])
	var none: int = int(_surface(TreeBuilder.build(cherry, 8.0, 0, false, mats, "summer", false, false, 0.0), "fruit")[0])
	_check(third > 0 and third < full and none == 0, "picked levels thin the cherries: %d, %d, %d" % [full, third, none])

	# Stalks keep their own colour: the Night plum's fruit_color recolours the plums only.
	var plum_arrays: Array = _surface(TreeBuilder.build(rows["night_plum"], 8.0, 0, false, mats, "summer", false, false, 1.0), "fruit")[1]
	var stalks_ok: bool = not plum_arrays.is_empty()
	var stalks: int = 0

	if stalks_ok:
		var uvs: PackedVector2Array = plum_arrays[Mesh.ARRAY_TEX_UV]
		var colors: PackedColorArray = plum_arrays[Mesh.ARRAY_COLOR]

		for k in range(uvs.size()):
			if uvs[k] == TreeBuilder.FRUIT_STALK_UV:
				stalks += 1
				stalks_ok = stalks_ok and colors[k].g > colors[k].b and colors[k].g > 0.3

	_check(stalks_ok and stalks > 0, "Night plum stalks stay green-brown (%d stalk vertices)" % stalks)

	# Berry bushes and ground berries: fruit on the berry surface, fewer triangles on the middle model, none when picked bare.
	for bush in ["raspberry", "bramble", "elder", "sea_buckthorn", "hawthorn", "blackthorn", "wild_strawberry", "cranberry"]:
		var row: Dictionary = rows.get(bush, {})

		if row.is_empty():
			_check(false, "%s row found" % bush)
			continue

		var season: String = str((row.get("season", ["summer"]) as Array)[0])
		var h: float = float(row["height_m"][1])
		var most: int = 0

		for v in range(3):
			var near_tris: int = int(_surface(TreeBuilder.build(row, h, v, false, mats, season, false, false), "berry")[0])
			var mid_tris: int = int(_surface(TreeBuilder.build(row, h, v, false, mats, season, false, true), "berry")[0])
			var bare: int = int(_surface(TreeBuilder.build(row, h, v, false, mats, season, true, false), "berry")[0])
			print("%s (%s) variant %d: berry triangles near %d, mid %d, picked %d" % [bush, season, v, near_tris, mid_tris, bare])
			most = maxi(most, near_tris)
			_check(near_tris > 0, "%s variant %d has berries in %s" % [bush, v, season])
			_check(bare < near_tris, "%s variant %d picked bare draws fewer berry triangles" % [bush, v])

			if row.has("mid_m"):
				_check(mid_tris < near_tris, "%s variant %d middle model draws fewer berry triangles (beads)" % [bush, v])

		_check(most <= 5200, "%s berries stay near 5,000 triangles or fewer (%d)" % [bush, most])

	print("fruit shapes test: %d failures" % _failures)
	quit(_failures)

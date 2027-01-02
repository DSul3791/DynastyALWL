extends SceneTree

# World looks WORST_TEN items 8 and 9 (coordinator 1 Jan 2027): smooth oak and maple limbs, drooping pine pads. (Items 6 blossom and 1 reed plumes
# were split out on 2 Jan 2027 with the fruit pass: /mnt/project-files/world-looks/plants/FRUIT_LOOKS_PLAN_IMPLEMENTATION.md (project files).)
# Prints the triangle count of each near model (run it on the base too, for the before numbers).
#   godot --headless --path . --script res://src/worldgen/tools/test_plant_looks.gd

const TreeBuilder := preload("res://src/flora/tree_builder.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


func _triangles(mesh: ArrayMesh, want: String = "") -> int:
	var total: int = 0

	for s in range(mesh.get_surface_count()):
		var mat: Material = mesh.surface_get_material(s)

		if want == "" or (mat != null and mat.resource_name == want):
			var arrays: Array = mesh.surface_get_arrays(s)
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			@warning_ignore("integer_division")
			total += index.size() / 3 if index.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3

	return total


func _init() -> void:
	var rows: Dictionary = {}

	for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json")).get("entries", []):
		rows[str(row.get("name", ""))] = row

	var plain: StandardMaterial3D = StandardMaterial3D.new()
	var fruit: StandardMaterial3D = StandardMaterial3D.new()
	fruit.resource_name = "fruit"
	var bark: StandardMaterial3D = StandardMaterial3D.new()
	bark.resource_name = "bark"
	var mats: Dictionary = {"bark": bark, "broad": plain, "conifer": plain, "fruit": fruit, "berry": plain}

	# Items 8, 9: the near model's triangles, all surfaces and the bark surface (for the before/after numbers).
	for name in ["oak", "maple", "scots_pine"]:
		var row: Dictionary = rows.get(name, {})
		_check(not row.is_empty(), "%s row found" % name)

		if row.is_empty():
			continue

		var total: int = 0
		var wood: int = 0

		for v in range(4):
			var mesh: ArrayMesh = TreeBuilder.build(row, float(row["height_m"][1]), v, false, mats, "summer", false, false, 1.0)
			total += _triangles(mesh)
			wood += _triangles(mesh, "bark")

		print("COUNT %s near model triangles, sum of 4 variants: all %d, bark %d" % [name, total, wood])
		_check(total > 0, "%s builds" % name)

	print("test_plant_looks: %d failures" % _failures)
	quit(1 if _failures > 0 else 0)

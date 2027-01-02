extends SceneTree

# Fruit looks slice 1 gate (FRUIT_LOOKS_PLAN.md 6): a game on Low builds exactly the old fruit meshes. Prints one hash a species of every Low
# surface (vertices, normals, UV, colours, indices) for the slice's species in all seasons. Run on the base and the head: the LOW_HASH lines must match.
# Uses only calls the base has.
#   godot --headless --path . --script res://tools/low_fruit_hash.gd

const TreeBuilderScript := preload("res://src/flora/tree_builder.gd")


func _init() -> void:
	TreeBuilderScript.low_wood = true
	var materials: Dictionary = {"bark": StandardMaterial3D.new(), "broad": StandardMaterial3D.new()}
	var wanted: Array = ["sour_cherry", "wild_cherry", "plum", "raspberry", "elder", "sea_buckthorn"]

	for e in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))["entries"]:
		if not wanted.has(str(e["name"])):
			continue

		var ctx: HashingContext = HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)

		for season in ["spring", "summer", "autumn", "winter"]:
			for v in range(2):
				for surface in TreeBuilderScript.build_surfaces(e, 3.0 if str(e.get("shape", "")) == "shrub" else 8.0, v, false, materials, season):
					var arrays: Array = surface[0]

					for part in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR, Mesh.ARRAY_INDEX]:
						ctx.update(var_to_bytes(arrays[part]))

		print("LOW_HASH %s %s" % [str(e["name"]), ctx.finish().hex_encode()])

	quit(0)

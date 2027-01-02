extends Node3D

# One tree on the game's own bark and leaf materials (flora_view.gd _make_tree_materials), for tools/shot_node.gd: before and after pictures of
# bark and leaf textures (world looks W5). Unlike tools/flora_model_view.gd (plain materials), this shows the textures, furrows, moss and relief.
# The leaf tint comes from the instance in the game (a MultiMesh); here a fixed summer green or autumn orange replaces it.
#   godot --path . --script res://tools/shot_node.gd -- --script=res://tools/tree_look_view.gd --species=oak --quality=3 --out=C:/temp/oak.png
#   --species=NAME (a flora.json tree)  --h=METRES (default 12)  --quality=0..3 (0 Low: no normal maps)  --leaf=summer|autumn

const TreeBuilderScript := preload("res://src/flora/tree_builder.gd")
const FloraViewScript := preload("res://src/flora/flora_view.gd")


func _init() -> void:
	var species: String = "oak"
	var h: float = 12.0
	var quality: int = 3
	var leaf: String = "summer"

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--species="):
			species = a.trim_prefix("--species=")
		elif a.begins_with("--h="):
			h = float(a.trim_prefix("--h="))
		elif a.begins_with("--quality="):
			quality = int(a.trim_prefix("--quality="))
		elif a.begins_with("--leaf="):
			leaf = a.trim_prefix("--leaf=")

	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))
	var entry: Dictionary = {}

	for e in table["entries"]:
		if str(e["name"]) == species:
			entry = e

	if entry.is_empty():
		push_error("tree_look_view: no flora row named " + species)
		return

	var view = FloraViewScript.new()
	view._make_tree_materials()

	if view.has_method("set_quality"):
		view.set_quality(quality)

	var colour: String = "vec3(0.34, 0.5, 0.2)" if leaf == "summer" else "vec3(0.95, 0.45, 0.1)"
	var materials: Dictionary = {}

	for key in view._tree_materials:
		var material: ShaderMaterial = view._tree_materials[key] as ShaderMaterial

		if material != null and material.shader != null and material.shader.code.contains("tint = INSTANCE_CUSTOM.rgb;"):
			var fixed: ShaderMaterial = material.duplicate() as ShaderMaterial
			var shader: Shader = Shader.new()
			shader.code = material.shader.code.replace("tint = INSTANCE_CUSTOM.rgb;", "tint = %s;" % colour)
			fixed.shader = shader
			materials[key] = fixed
		else:
			materials[key] = view._tree_materials[key]

	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = TreeBuilderScript.build(entry, h, 0, false, materials)
	add_child(node)
	view.free()

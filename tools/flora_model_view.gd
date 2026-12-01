extends Node3D

# One flora model built by src/flora/tree_builder.gd for tools/shot_node.gd (Kathleen): an offline four-view picture of a species or a new model name before it has a flora.json row. The entry is
# copied from a real row (--like, default tall_grass) and given the model, name and size you pass; the real build function and vertex colours are used, plain materials (no leaf textures).
#   godot --path . --script res://tools/shot_node.gd -- --script=res://tools/flora_model_view.gd --species=fallen_log --model=fallen_log --h=4 --crown=0.5 --trunk=0.2 --out=C:/temp/log.png --height=2
#   --species=NAME --model=MODEL --h=METRES --crown=M --trunk=M [--like=ROWNAME] [--far=1] [--season=summer] [--variants=N]   (N builds of variant 0..N-1 side by side, for the variety of a species)
#   --sky=day|night  petals and mushrooms on the game's own PETAL_SHADER and FUNGUS_SHADER (flora_view.gd), as set_day_sky sets them: by day a night flower is
#   shut (stems only), at night it is open with its faint sheen and a Lumencap glows. Without --sky they keep the plain material (every petal drawn).

const TreeBuilderScript := preload("res://src/flora/tree_builder.gd")
const FloraViewScript := preload("res://src/flora/flora_view.gd")


func _init() -> void:
	var species: String = "tall_grass"
	var model: String = ""
	var h: float = 1.0
	var crown: float = 0.5
	var trunk: float = 0.0
	var like: String = "tall_grass"
	var far: bool = false
	var season: String = ""
	var variants: int = 1
	var sky: String = ""

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--species="):
			species = a.trim_prefix("--species=")
		elif a.begins_with("--model="):
			model = a.trim_prefix("--model=")
		elif a.begins_with("--h="):
			h = float(a.trim_prefix("--h="))
		elif a.begins_with("--crown="):
			crown = float(a.trim_prefix("--crown="))
		elif a.begins_with("--trunk="):
			trunk = float(a.trim_prefix("--trunk="))
		elif a.begins_with("--like="):
			like = a.trim_prefix("--like=")
		elif a.begins_with("--season="):
			season = a.trim_prefix("--season=")
		elif a.begins_with("--variants="):
			variants = int(a.trim_prefix("--variants="))
		elif a.begins_with("--sky="):
			sky = a.trim_prefix("--sky=")
		elif a.begins_with("--far="):
			far = a.trim_prefix("--far=") == "1"

	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))
	var entry: Dictionary = {}

	for e in table["entries"]:
		if str(e["name"]) == like:
			entry = (e as Dictionary).duplicate(true)

	if entry.is_empty():
		push_error("flora_model_view: no flora row named " + like)
		return

	entry["name"] = species
	entry["model"] = model if model != "" else species
	entry["crown_m"] = crown
	entry["trunk_m"] = trunk
	entry["height_m"] = [h, h]
	var materials: Dictionary = {}

	for key in ["bark", "birch_bark", "smooth_bark", "chrome", "ember", "broad", "conifer", "palm", "grass", "twig", "oak", "willow", "rowan", "maple", "witness"]:
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 1.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		materials[key] = m

	if sky != "":
		var night: bool = sky == "night"
		var petal_shader: Shader = Shader.new()
		petal_shader.code = FloraViewScript.PETAL_SHADER
		var petal: ShaderMaterial = ShaderMaterial.new()
		petal.shader = petal_shader
		petal.set_shader_parameter("shut", 0.0 if night else 1.0)
		petal.set_shader_parameter("night_sheen", FloraViewScript.PETAL_SHEEN_NIGHT if night else 0.0)
		materials["petal"] = petal
		var fungus_shader: Shader = Shader.new()
		fungus_shader.code = FloraViewScript.FUNGUS_SHADER
		var fungus: ShaderMaterial = ShaderMaterial.new()
		fungus.shader = fungus_shader
		fungus.set_shader_parameter("night_glow", FloraViewScript.MUSHROOM_GLOW_NIGHT if night else 0.0)
		materials["fungus"] = fungus

	for v in range(variants):
		var mesh: ArrayMesh = TreeBuilderScript.build(entry, h, v, far, materials, season)

		if mesh == null:
			push_error("flora_model_view: the builder made no mesh for " + species)
			return

		var node: MeshInstance3D = MeshInstance3D.new()
		node.mesh = mesh
		node.position = Vector3((float(v) - float(variants - 1) * 0.5) * crown * 2.4, 0.0, 0.0)
		add_child(node)

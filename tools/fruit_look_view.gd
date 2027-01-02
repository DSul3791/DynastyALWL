extends SceneTree

# Fruit and berries at play distance (world looks fruit pass, coordinator 1 Jan 2027): one plant on the game's tree materials, ripe or picked, seen
# from several distances with the game's field of view, one PNG a distance. Picked = fruit_share 0 for a fruit tree, the stripped build for a bush.
# Needs a window (real renderer). Not the in-game light, but the same meshes, shaders and vertex colours.
#   godot --path . --script res://tools/fruit_look_view.gd -- --species=sour_cherry --season=summer --picked=false --mid=false --h=8
#       --distances=3,15,25 --out=C:/DynastyLane/logs/fruit_cherry_ripe [--quality=1]
#   --quality: 0 Low (old fruit diamonds), 1-3 grown fruit (fruit looks plan; default 3).
#   writes <out>_<d>m.png for each distance.

const TreeBuilderScript := preload("res://src/flora/tree_builder.gd")
const FloraViewScript := preload("res://src/flora/flora_view.gd")


func _initialize() -> void:
	var species: String = "sour_cherry"
	var season: String = "summer"
	var picked: bool = false
	var mid: bool = false
	var h: float = 8.0
	var distances: Array = [3.0, 15.0, 25.0]
	var out: String = "user://fruit"
	var quality: int = 3

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--species="):
			species = a.trim_prefix("--species=")
		elif a.begins_with("--season="):
			season = a.trim_prefix("--season=")
		elif a.begins_with("--picked="):
			picked = a.trim_prefix("--picked=") == "true"
		elif a.begins_with("--mid="):
			mid = a.trim_prefix("--mid=") == "true"
		elif a.begins_with("--h="):
			h = float(a.trim_prefix("--h="))
		elif a.begins_with("--distances="):
			distances = []
			for part in a.trim_prefix("--distances=").split(","):
				distances.append(float(part))
		elif a.begins_with("--quality="):
			quality = int(a.trim_prefix("--quality="))
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")

	var entry: Dictionary = {}

	for e in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))["entries"]:
		if str(e["name"]) == species:
			entry = e

	if entry.is_empty():
		push_error("fruit_look_view: no flora row named " + species)
		quit(1)
		return

	TreeBuilderScript.low_wood = quality == 0   # as terrain_client sets it
	var view = FloraViewScript.new()
	view._make_tree_materials()

	if quality >= 1:
		view._fruit_grow = true
		view._apply_fruit_grow()
	var materials: Dictionary = {}

	for key in view._tree_materials:
		var material: ShaderMaterial = view._tree_materials[key] as ShaderMaterial

		if material != null and material.shader != null and material.shader.code.contains("tint = INSTANCE_CUSTOM.rgb;"):
			var fixed: ShaderMaterial = material.duplicate() as ShaderMaterial
			var shader: Shader = Shader.new()
			shader.code = material.shader.code.replace("tint = INSTANCE_CUSTOM.rgb;", "tint = vec3(0.34, 0.5, 0.2);")
			fixed.shader = shader
			materials[key] = fixed
		else:
			materials[key] = view._tree_materials[key]

	var is_tree: bool = str(entry.get("kind", "")) == "tree"
	var mesh: ArrayMesh = TreeBuilderScript.build(entry, h, 0, false, materials, season, picked and not is_tree, mid, 0.0 if picked and is_tree else 1.0)
	view.free()

	var scene: Node3D = Node3D.new()
	root.add_child(scene)
	var plant: MeshInstance3D = MeshInstance3D.new()
	plant.mesh = mesh
	scene.add_child(plant)

	var ground: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	ground.mesh = plane
	var ground_mat: StandardMaterial3D = StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.3, 0.42, 0.18)
	ground.material_override = ground_mat
	scene.add_child(ground)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.shadow_enabled = true
	scene.add_child(sun)
	var env: WorldEnvironment = WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	scene.add_child(env)

	var cam: Camera3D = Camera3D.new()
	cam.fov = 70.0
	scene.add_child(cam)
	root.size = Vector2i(1920, 1080)
	var aabb: AABB = mesh.get_aabb()
	var look: Vector3 = aabb.get_center()

	for d in distances:
		var dist: float = float(d)
		cam.position = look + Vector3(0.0, 1.7 - look.y, dist + aabb.size.z * 0.5)   # eye height, in front of the plant
		cam.look_at(look)

		for key in ["fruit", "berry"]:   # the grow uniforms FloraView.update sets in the game
			var fruit_mat: ShaderMaterial = materials.get(key) as ShaderMaterial
			if fruit_mat != null:
				fruit_mat.set_shader_parameter("eye_pos", cam.position)
				fruit_mat.set_shader_parameter("m_per_px", 2.0 * tan(deg_to_rad(cam.fov * 0.5)) / 1080.0)
		for _f in range(8):
			await process_frame
		var image: Image = root.get_viewport().get_texture().get_image()
		var path: String = "%s_%dm.png" % [out, int(dist)]
		image.save_png(path)
		print("fruit_look_view: saved ", path)

	quit(0)

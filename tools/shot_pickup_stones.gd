extends SceneTree

# The six loose-stone models side by side on grass, photographed in seconds (QA #57: three of them were tan, ochre and dark brown and read as
# dung). The look rig's dropped stones use the fallback shape, not these models, so this draws them the way the world does: each mesh from
# inventory_view.gd pickup_mesh (the same material code as _pickup_group), at the middle of _dress_natural's size (STONE_SCALE), resting
# on the ground. Run it twice for the before and after pictures: --before keeps every model's own colours. No server, no world, not the
# game's lighting.
#
#   godot --path . --script res://tools/shot_pickup_stones.gd -- --out=C:/DynastyLane/logs/<job>/shots [--before]
#   options: --angles="name:deg:dist:height;..."  camera deg round the row's middle (0 = in front), dist m, height m
#                                                 (default front:0:0.9:0.45;high:0:0.7:0.9;close:20:0.4:0.25)
# Needs a window and a GPU like tools/shot_held.gd; under --headless nothing is drawn and it exits 4.
# Prints one "shot stones: saved PATH" line per picture, and "shot stones: missing FILE" for a model that is not there; exit 4 when a
# picture was not saved or a model is missing.

const InventoryView := preload("res://src/client/inventory_view.gd")

const SIZE := Vector2i(1280, 720)
const GAP_M := 0.22


func _init() -> void:
	var out: String = "user://shots"
	var before: bool = false
	var angles_text: String = "front:0:0.9:0.45;high:0:0.7:0.9;close:20:0.4:0.25"

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a == "--before":
			before = true
		elif a.begins_with("--angles="):
			angles_text = a.trim_prefix("--angles=")

	DirAccess.make_dir_recursive_absolute(out)
	var vp: SubViewport = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.78, 0.92)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.68)
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var floor_mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(10, 10)
	var floor_material: StandardMaterial3D = StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.30, 0.42, 0.20)   # short grass
	plane.material = floor_material
	floor_mesh.mesh = plane
	vp.add_child(floor_mesh)
	root.add_child(vp)

	var files: Array = []

	for group in ["stone_smooth", "stone_rough"]:
		for file in InventoryView.PICKUP_FILES[group]:
			files.append([group, file])

	var missing: int = 0
	var size: float = (InventoryView.STONE_SCALE.x + InventoryView.STONE_SCALE.y) * 0.5

	for i in files.size():
		var mesh: Mesh = InventoryView.pickup_mesh(files[i][0], files[i][1], not before)

		if mesh == null:
			missing += 1
			print("shot stones: missing %s" % files[i][1])
			continue

		var stone: MeshInstance3D = MeshInstance3D.new()
		stone.mesh = mesh
		stone.scale = Vector3.ONE * size
		stone.rotation.y = 0.6 * i
		stone.position = Vector3((i - (files.size() - 1) * 0.5) * GAP_M, InventoryView.STONE_LIFT_M, 0.0)   # the meshes rest on y = 0
		vp.add_child(stone)
		print("shot stones: %d %s%s" % [i + 1, files[i][1], " (grey)" if not before and files[i][1] in InventoryView.STONE_GREY_OVER else ""])

	var cam: Camera3D = Camera3D.new()
	cam.fov = 60.0
	vp.add_child(cam)
	await process_frame
	var saved: int = 0
	var wanted: int = 0
	var aim: Vector3 = Vector3(0.0, 0.04, 0.0)

	for spec in angles_text.split(";", false):
		var bits: PackedStringArray = spec.split(":")

		if bits.size() < 4:
			continue

		wanted += 1
		var look: Vector3 = Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(float(bits[1])))
		cam.global_position = look * float(bits[2]) + Vector3(0.0, float(bits[3]), 0.0)
		cam.look_at(aim, Vector3.UP)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = vp.get_texture().get_image()
		var path: String = "%s/pickup_stones_%s_%s.png" % [out, "before" if before else "after", bits[0]]

		if image != null and image.save_png(path) == OK:
			saved += 1
			print("shot stones: saved %s" % path)
		else:
			print("shot stones: FAILED to save %s" % path)

	print("shot stones: %d picture(s), %d model(s) missing" % [saved, missing])
	quit(0 if saved == wanted and saved > 0 and missing == 0 else 4)

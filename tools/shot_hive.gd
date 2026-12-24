extends SceneTree

# A wild hive on its trunk, photographed in seconds (Dave 23 Dec 2026: "fix ours to resemble these", his photos of real comb nests). The look rig
# cannot hang a hive on a tree, so this draws one the way the game does: the Wild beehive look (basic_look "comb_hive") at the server's spot
# beside a trunk (server_items._hive_row: 0.12 m off the bark at Vector2.from_angle(yaw) in x and z), lifted and scaled as inventory_view
# draws a loose look (+0.16 m, x1.8) and turned by -yaw so its back is on the bark. A plain brown cylinder stands in for the trunk. No server,
# no world, not the game's lighting; one PNG per camera angle.
#
#   godot --path . --script res://tools/shot_hive.gd -- --out=C:/DynastyLane/logs/<job>/shots [--yaw=0.7] [--trunk=0.25] [--up=1.8]
#   options: --angles="name:deg:dist:height;..."  camera deg round the trunk from the hive's front (0 front, 90 its side), dist m from the hive,
#                                                 height m above the ground (default front:0:2.5:1.7;side:90:2.5:1.7;three_q:40:2.0:1.4;close:15:1.1:1.6;below:10:1.6:0.6)
# Needs a window and a GPU like tools/shot_held.gd; under --headless nothing is drawn and it exits 4.
# Prints one "shot hive: saved PATH" line per picture; exit 4 when a picture was not saved.

const BasicLook := preload("res://src/client/basic_look.gd")

const SIZE := Vector2i(1280, 720)
const DROP_SCALE := 1.8    # inventory_view BASIC_DROP_SCALE
const LIFT_M := 0.16       # inventory_view: row pos + 0.12, then _dress_item + 0.04
const OFF_BARK_M := 0.12   # server_items._hive_row


func _init() -> void:
	var out: String = "user://shots"
	var yaw: float = 0.7
	var trunk_r: float = 0.25
	var up: float = 1.8
	var angles_text: String = "front:0:2.5:1.7;side:90:2.5:1.7;three_q:40:2.0:1.4;close:15:1.1:1.6;below:10:1.6:0.6"

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--yaw="):
			yaw = float(a.trim_prefix("--yaw="))
		elif a.begins_with("--trunk="):
			trunk_r = float(a.trim_prefix("--trunk="))
		elif a.begins_with("--up="):
			up = float(a.trim_prefix("--up="))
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
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var floor_mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(20, 20)
	var floor_material: StandardMaterial3D = StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.32, 0.42, 0.22)
	plane.material = floor_material
	floor_mesh.mesh = plane
	vp.add_child(floor_mesh)
	var trunk: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = trunk_r * 0.85
	cyl.bottom_radius = trunk_r
	cyl.height = 8.0
	var bark: StandardMaterial3D = StandardMaterial3D.new()
	bark.albedo_color = Color(0.33, 0.26, 0.2)
	bark.roughness = 1.0
	cyl.material = bark
	trunk.mesh = cyl
	trunk.position = Vector3(0.0, 4.0, 0.0)
	vp.add_child(trunk)
	root.add_child(vp)

	var side: Vector2 = Vector2.from_angle(yaw) * (maxf(trunk_r, 0.1) + OFF_BARK_M)
	var hive: MeshInstance3D = MeshInstance3D.new()
	hive.mesh = BasicLook.mesh_for("wild_beehive")
	hive.position = Vector3(side.x, up + LIFT_M, side.y)
	hive.scale = Vector3.ONE * DROP_SCALE
	hive.rotation.y = -yaw
	vp.add_child(hive)

	var cam: Camera3D = Camera3D.new()
	cam.fov = 75.0
	vp.add_child(cam)
	await process_frame

	var outward: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))
	var saved: int = 0
	var wanted: int = 0

	for spec in angles_text.split(";", false):
		var bits: PackedStringArray = spec.split(":")

		if bits.size() < 4:
			continue

		wanted += 1
		var deg: float = deg_to_rad(float(bits[1]))
		var look: Vector3 = outward.rotated(Vector3.UP, deg)
		var aim: Vector3 = hive.position + Vector3(0.0, 0.42, 0.0)   # the middle of the combs (comb_hive rises about 0.85 m from its origin)
		cam.global_position = Vector3(aim.x, 0.0, aim.z) + look * float(bits[2]) + Vector3(0.0, float(bits[3]), 0.0)
		cam.look_at(aim, Vector3.UP)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = vp.get_texture().get_image()
		var path: String = "%s/wild_hive_%s.png" % [out, bits[0]]

		if image != null and image.save_png(path) == OK:
			saved += 1
			print("shot hive: saved %s (angle %s, %s m, %s m up, yaw %.2f)" % [path, bits[1], bits[2], bits[3], yaw])
		else:
			print("shot hive: FAILED to save %s" % path)

	print("shot hive: %d picture(s)" % saved)
	quit(0 if saved == wanted and saved > 0 else 4)

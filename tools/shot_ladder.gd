extends SceneTree

# Defend the town slice 3 (plan /mnt/project-files/design/DEFEND_TOWN_PLAN.md): does a player on a wall Ladder see over the Palisade?
# Builds three Palisade pieces end to end and one Ladder in_m in front of the middle one, as Pax lays them (town_walls.gd ladder_spots:
# the same turn as the wall, 0.4 m inside), from the game's own looks (BasicLook.mesh_for), and photographs:
#   side    the wall and the ladder from the side
#   climber the first-person view of a player one step below the ladder's top (ladder_climb.gd: HEIGHT_M, HOLD_M), looking over the wall
#   behind  the ladder from 4 m inside the wall
# It also prints the numbers: the Palisade's top, the climber's eye, and where holding W at the top puts him (ladder_climb.gd TOP_STEP_M).
# No server, no world: the real meshes only (models need git-lfs: a stub prints "placeholder look").
#
#   godot --path . --script res://tools/shot_ladder.gd -- --out=C:/DynastyLane/logs/<job>/shots
#   options: --in=0.4   ladder distance in front of the wall (town_walls.json ladders.in_m)
#            --eye=1.6  eye height over the feet
# Needs a window and a GPU like tools/shot_node.gd; under --headless the numbers still print, the pictures are blank.
# Prints "shot ladder: saved PATH" per picture and "shot ladder: palisade top Y m, eye Y m, over by D m: SEES OVER | DOES NOT SEE OVER".

const BasicLook := preload("res://src/client/basic_look.gd")
const LadderClimb := preload("res://src/client/ladder_climb.gd")

const SIZE := Vector2i(1280, 720)


func _initialize() -> void:
	var out: String = "user://shots"
	var in_m: float = 0.4
	var eye: float = 1.6

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--in="):
			in_m = float(a.trim_prefix("--in="))
		elif a.begins_with("--eye="):
			eye = float(a.trim_prefix("--eye="))

	DirAccess.make_dir_recursive_absolute(out)
	var vp: SubViewport = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.78, 0.92)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.68)
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var ground: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(60, 60)
	var gm: StandardMaterial3D = StandardMaterial3D.new()
	gm.albedo_color = Color(0.32, 0.42, 0.22)
	plane.material = gm
	ground.mesh = plane
	vp.add_child(ground)
	root.add_child(vp)

	for item in ["log_palisade", "ladder"]:
		if not BasicLook.has_look(item) or BasicLook.model_waiting(item):
			print("shot ladder: %s: placeholder look (models not loaded?)" % item)

	var wall_top: float = 0.0

	for k in [-1, 0, 1]:   # three pieces end to end (footprint_x 2 m) along x; the wall's inside is -z
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = BasicLook.mesh_for("log_palisade")
		mi.position = Vector3(2.0 * float(k), 0.0, 0.0)
		vp.add_child(mi)

		if mi.mesh != null:
			wall_top = maxf(wall_top, mi.mesh.get_aabb().end.y)

	var lad: MeshInstance3D = MeshInstance3D.new()
	lad.mesh = BasicLook.mesh_for("ladder")
	lad.position = Vector3(0.0, 0.0, -in_m)
	vp.add_child(lad)
	var feet: float = LadderClimb.HEIGHT_M - 0.1 - 0.3   # one step below the top (the top-out starts at HEIGHT_M - 0.1)
	var eye_y: float = feet + eye
	var hold_z: float = -in_m - LadderClimb.HOLD_M   # the body hangs HOLD_M in front of the rails, on the inside
	print("shot ladder: palisade top %.2f m, ladder %.2f m, eye %.2f m, over by %.2f m: %s" % [wall_top, lad.mesh.get_aabb().end.y if lad.mesh != null else 0.0,
		eye_y, eye_y - wall_top, "UNKNOWN (no Palisade model)" if wall_top <= 0.0 else ("SEES OVER" if eye_y > wall_top + 0.1 else "DOES NOT SEE OVER")])
	print("shot ladder: holding W at the top puts the player %.2f m beyond the ladder, %.2f m %s the wall line, %.2f m up" % [LadderClimb.TOP_STEP_M,
		absf(-in_m + LadderClimb.TOP_STEP_M), "outside" if -in_m + LadderClimb.TOP_STEP_M > 0.0 else "inside", LadderClimb.HEIGHT_M + 0.1])
	var marker: MeshInstance3D = MeshInstance3D.new()   # the climber's eye: a small red ball in the side and behind views
	var ball: SphereMesh = SphereMesh.new()
	ball.radius = 0.12
	ball.height = 0.24
	var bm: StandardMaterial3D = StandardMaterial3D.new()
	bm.albedo_color = Color(0.9, 0.1, 0.1)
	ball.material = bm
	marker.mesh = ball
	marker.position = Vector3(0.0, eye_y, hold_z)
	vp.add_child(marker)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 70.0
	vp.add_child(cam)
	var views: Array = [
		["side", Vector3(9.0, 3.0, -2.0), Vector3(0.0, 2.5, -0.5)],
		["behind", Vector3(1.5, 2.2, -4.5), Vector3(0.0, 3.0, 0.0)],
		["climber", Vector3(0.0, eye_y, hold_z + 0.15), Vector3(0.0, eye_y - 1.2, 8.0)]]
	var saved: int = 0

	if DisplayServer.get_name() == "headless":
		print("shot ladder: headless: no pictures")
		quit(4)
		return

	for v in views:
		marker.visible = str(v[0]) != "climber"
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		await process_frame
		var shot: Image = vp.get_texture().get_image()

		if shot == null or shot.is_empty():
			continue

		var path: String = out.path_join("ladder_%s.png" % str(v[0]))

		if shot.save_png(path) == OK:
			saved += 1
			print("shot ladder: saved ", path)

	quit(0 if saved == views.size() else 4)

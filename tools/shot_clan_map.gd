extends SceneTree

# The Clan map on a wall (R-MAP-CLAN-WALL slice 2, QA #211), photographed in seconds. No server and no world: a plain wall, the Clan map
# look (piece_look.gd clan_map) hung on it as the game hangs it, and a made-up wall map (a coast, a river, woods and a hill round the frame,
# 3 x 3 map blocks, a few marks) given to wall_map_view.gd as the server's blocks would be. Pictures: the frame with no wall map yet
# (the placeholder lines), the same frame with the wall map drawn on it (front, three-quarter, close), and the Look closely page (map_page.gd
# read only on the wall map, as the Journal shows it).
#
#   godot --path . --script res://tools/shot_clan_map.gd -- --out=C:/DynastyLane/logs/<job>/shots
# Needs a window and a GPU like tools/shot_hive.gd; under --headless nothing is drawn and it exits 4.
# Prints one "shot clan map: saved PATH" line per picture; exit 4 when a picture was not saved.

const PieceLook := preload("res://src/client/piece_look.gd")
const KnowledgeScript := preload("res://src/client/map_knowledge.gd")
const WallViewScript := preload("res://src/client/wall_map_view.gd")
const MapPageScript := preload("res://src/client/map_page.gd")

const SIZE := Vector2i(1280, 720)
const WALL_ID := 1

var vp: SubViewport
var cam: Camera3D
var saved: int = 0
var wanted: int = 0
var out: String = "user://shots"


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")

	DirAccess.make_dir_recursive_absolute(out)
	vp = SubViewport.new()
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
	sun.rotation_degrees = Vector3(-40, 20, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var wall: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(6.0, 3.5, 0.25)
	var plank: StandardMaterial3D = StandardMaterial3D.new()
	plank.albedo_color = Color(0.45, 0.33, 0.22)
	plank.roughness = 1.0
	box.material = plank
	wall.mesh = box
	wall.position = Vector3(0.0, 1.75, -0.07 - 0.125)   # the wall's face at z -0.07, as a snug piece hangs (piece_look.gd clan_map)
	vp.add_child(wall)
	var frame: Node3D = PieceLook.clan_map()
	vp.add_child(frame)
	root.add_child(vp)
	cam = Camera3D.new()
	cam.fov = 60.0
	vp.add_child(cam)
	await process_frame

	await _shot("clan_map_blank_front", Vector3(0.0, 1.6, 3.0))

	var known = KnowledgeScript.new()
	_fake_wall(known)
	var view = WallViewScript.new()
	view.knowledge = known
	view.frame_node = func(_id: int) -> Variant: return frame
	view.where = func() -> Vector3: return Vector3(0.0, 0.0, 3.0)
	root.add_child(view)

	for i in 600:   # the page paints its blocks on worker threads over some frames
		view._process(0.5)
		await process_frame

		if view.shows(WALL_ID) and view._views[WALL_ID]["page"]._dirty.is_empty() and int(view._views[WALL_ID]["page"]._job) < 0 and i > 30:
			break

	await _shot("clan_map_drawn_front", Vector3(0.0, 1.6, 3.0))
	await _shot("clan_map_drawn_three_q", Vector3(1.8, 1.7, 2.4))
	await _shot("clan_map_drawn_close", Vector3(0.2, 1.65, 1.2))

	# Look closely: the Map page read only on the wall map, from the frame, as the Journal shows it.
	var page_port: SubViewport = SubViewport.new()
	page_port.size = SIZE
	page_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(page_port)
	var back: ColorRect = ColorRect.new()
	back.color = Color(0.14, 0.11, 0.08)
	back.size = Vector2(SIZE)
	page_port.add_child(back)
	var page = MapPageScript.new()
	page.knowledge = known.wall_of(WALL_ID)
	page.editable = false
	page.show_you = false
	page.zoom = 3.0   # the made-up map is 3 x 3 blocks: fill the page with it
	page.position = Vector2(40, 60)
	page.size = Vector2(SIZE) - Vector2(80, 120)
	page.where = func() -> Vector3: return Vector3.ZERO
	page_port.add_child(page)
	page.follow = false
	page.centre = page._world_to_sketch(Vector3.ZERO)

	for i in 600:
		await process_frame

		if page._dirty.is_empty() and int(page._job) < 0 and i > 30:
			break

	await RenderingServer.frame_post_draw
	_save(page_port.get_texture().get_image(), "clan_map_look_closely")
	print("shot clan map: %d picture(s)" % saved)
	quit(0 if saved == wanted and saved > 0 else 4)


func _shot(name: String, at: Vector3) -> void:
	cam.global_position = at
	cam.look_at(Vector3(0.0, 1.6, 0.0), Vector3.UP)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save(vp.get_texture().get_image(), name)


func _save(image: Image, name: String) -> void:
	wanted += 1
	var path: String = "%s/%s.png" % [out, name]

	if image != null and image.save_png(path) == OK:
		saved += 1
		print("shot clan map: saved %s" % path)
	else:
		print("shot clan map: FAILED to save %s" % path)


# A made-up wall map round the frame at x 0, z 0: sea to the south-west, a river from the north, woods to the east, a hill to the north-east.
func _fake_wall(known) -> void:
	var wall = known.wall_of(WALL_ID, true)
	var side: int = wall.block_cells

	for bz in range(-1, 2):
		for bx in range(-1, 2):
			var cells: Dictionary = {}

			for j in side:
				for i in side:
					var cx: int = bx * side + i
					var cz: int = by_z(bz, side, j)
					var x: float = (float(cx) + 0.5) * wall.cell_m
					var z: float = (float(cz) + 0.5) * wall.cell_m
					var h: float = 6.0 + 40.0 * exp(-(pow(x - 260.0, 2.0) + pow(z + 260.0, 2.0)) / 40000.0) + 0.01 * (x - z)
					var water: int = 0

					if x + z < -420.0:
						water = 2   # the sea
						h = 0.0
					elif absf(x - 60.0 - 30.0 * sin(z / 90.0)) < 26.0 and z < 40.0:
						water = 3   # the river
						h = 4.0

					var trees: int = 2 if x > 120.0 and x < 420.0 and z > -40.0 and water == 0 else 0
					cells[i + j * side] = [60, h, water, trees]

			wall.set_block(Vector2i(bx, bz), cells)

	wall.set_pins([[1, 0.0, 0.0, "Our hall"], [2, 300.0, 120.0, "Bear den"], [3, -200.0, 40.0, "Good fishing"]])


static func by_z(bz: int, side: int, j: int) -> int:
	return bz * side + j

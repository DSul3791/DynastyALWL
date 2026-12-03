extends SceneTree

# A contact sheet of dead animals as the game draws a carcass row on the ground (inventory_view _make_carcass: animal_view dead_body, else the
# hand-built body of carcass_look.gd): one labelled cell each, every body scaled to fill its cell, so a kind that draws another kind's body shows
# (3 Dec 2026, PR #2189: a trapped grouse laid down was drawn as a deer). The label says which path drew it and the body's real length.
# Offline, the real meshes and models, a sun and a sky (not the game light). Needs the renderer, so not --headless.
#   godot --path . --script res://tools/dead_sheet.gd -- --animal=grouse,frog,seal,deer --out=C:/temp/dead.png [--cols=5] [--px=320] [--tilt=35]
# --live: each kind standing alive, side on, as the game builds it (animal_view _make_for_species: its models.json model, a model flock, else
# the code-built body); the label says "model" or "code-built" (3 Dec 2026: Dave asked for every animal checked against what it should be).
# --animal=all: every kind in animal_view KIND_OF_SPECIES but the bandit and the goblin (people, not animals).

const AnimalViewScript := preload("res://src/client/animal_view.gd")
const CarcassLook := preload("res://src/client/carcass_look.gd")
const CELL := 1.0       # metres per cell; each body is scaled to FILL of it
const FILL := 0.78


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("dead_sheet needs a window (real renderer): run it without --headless")
		quit(2)
		return

	var kinds: PackedStringArray = PackedStringArray()
	var out: String = "user://dead_sheet.png"
	var cols: int = 5
	var px: int = 320
	var tilt: float = 35.0
	var live: bool = false

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--animal="):
			kinds = a.trim_prefix("--animal=").split(",", false)
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--cols="):
			cols = maxi(1, int(a.trim_prefix("--cols=")))
		elif a.begins_with("--px="):
			px = maxi(64, int(a.trim_prefix("--px=")))
		elif a == "--live":
			live = true
		elif a.begins_with("--tilt="):
			tilt = clampf(float(a.trim_prefix("--tilt=")), 0.0, 75.0)

	if kinds.size() == 1 and kinds[0] == "all":
		kinds = PackedStringArray()

		for number in AnimalViewScript.KIND_OF_SPECIES:
			if not (str(AnimalViewScript.KIND_OF_SPECIES[number]) in ["bandit", "goblin"]):
				kinds.append(str(AnimalViewScript.KIND_OF_SPECIES[number]))

	cols = mini(cols, maxi(kinds.size(), 1))
	var rows: int = ceili(float(kinds.size()) / float(cols))
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(cols * px, rows * px)
	vp.own_world_3d = true
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.78, 0.92)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.62, 0.66)
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var ground: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(float(cols) * CELL + 4.0, float(rows) * _row_step(tilt) + 4.0)
	var gm: StandardMaterial3D = StandardMaterial3D.new()
	gm.albedo_color = Color(0.34, 0.44, 0.24)
	plane.material = gm
	ground.mesh = plane
	vp.add_child(ground)
	root.add_child(vp)
	var view: Node3D = AnimalViewScript.new()   # in the tree, so a model's death clip pose is set as it would be in play
	vp.add_child(view)
	var bodies: Array = []

	for n in kinds.size():
		var kind: String = kinds[n]
		var body: Node3D = null
		var path: String = ""

		if live:
			var number: Variant = AnimalViewScript.KIND_OF_SPECIES.find_key(kind)

			if number == null:
				print("dead_sheet: %s is not a live animal kind (KIND_OF_SPECIES)" % kind)
				body = Node3D.new()
				path = "unknown kind"
			else:
				var row: Dictionary = view._model_rows().get(kind, {})
				body = view._make_model(int(number), 0) if not row.has("flock_of") else null
				path = "model" if body != null else ("model flock" if row.has("flock_of") else "code-built")

				if body == null:
					body = view._make_for_species(int(number), 0)

				if body == null:
					body = Node3D.new()
					path = "nothing drawn"

				body.rotation.y = -PI * 0.5   # side on: the animal faces -z, turned to face the left of the picture
		else:
			body = view.dead_body(kind, -1, 0, Vector3.INF)
			path = "own body" if body != null else "stand-in"

			if body == null:
				body = CarcassLook.build(kind)

		var holder: Node3D = Node3D.new()
		holder.position = _cell_at(n, cols, rows, tilt)
		vp.add_child(holder)
		holder.add_child(body)
		bodies.append([kind, path, holder, body])

	await process_frame
	await process_frame

	for b in bodies:
		var holder: Node3D = b[2]
		# The game's own measure (animal_view _model_bounds): a skinned model is measured by its posed bones, whose file can keep a centimetre
		# scale the mesh box never sees (3 Dec 2026: the bears, pronghorn and owl measured 1 cm, were drawn 80 times too big as a black spike).
		var meshes: Array = holder.find_children("*", "MeshInstance3D", true, false)
		var box: AABB = _flock_bounds(view, holder) if str(b[1]) == "model flock" else view._model_bounds(holder, meshes)

		if not meshes.is_empty():   # and the skin through its bind: the sheet draws the file's own pose, unanimated, and a crow's import pose has its wings spread past its bones
			box = box.merge(view._model_bounds(holder, meshes, true))
		var longest: float = maxf(box.size.x, box.size.z)
		var fit: float = CELL * (FILL if not live else 0.68) / maxf(maxf(longest, box.size.y), 0.01)   # live animals stand up: a little more room for the label in front   # the tallest side too: the elk's antlers stand higher than it is long
		var centre: Vector3 = box.get_center()
		(b[3] as Node3D).position -= Vector3(centre.x, 0.0, centre.z)
		holder.scale = Vector3.ONE * fit
		print("dead_sheet: %s -> %s, %.2f m long, %.2f m high" % [b[0], b[1], longest, box.size.y])
		var label: Label3D = Label3D.new()
		label.text = "%s  (%s, %.1f m)" % [b[0], b[1], longest]
		label.font_size = 36
		label.pixel_size = CELL / 700.0
		label.outline_size = 8
		label.rotation_degrees = Vector3(-90.0 + tilt, 0.0, 0.0)
		label.position = holder.position + Vector3(0.0, 0.02, _row_step(tilt) * 0.42)
		vp.add_child(label)

	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(rows) * CELL   # each row is CELL tall on screen (_row_step), so no sky above or below the grid
	cam.rotation_degrees = Vector3(-90.0 + tilt, 0, 0)
	cam.position = Vector3(0, 8.0 * cos(deg_to_rad(tilt)), 8.0 * sin(deg_to_rad(tilt)))
	vp.add_child(cam)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	for k in 4:
		await process_frame

	var image: Image = vp.get_texture().get_image()

	if image == null:
		printerr("dead_sheet: the viewport gave no image")
		quit(1)
		return

	image.save_png(out)
	print("dead_sheet: saved %s, %d animals" % [out, kinds.size()])
	quit()


# A model flock (duck, crow ...): every bird's posed bones, not the first bird's alone (3 Dec 2026: a crow flock measured one 0.3 m bird and was drawn three cells wide).
func _flock_bounds(view: Node3D, holder: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true

	for sk in holder.find_children("*", "Skeleton3D", true, false):
		var to_holder: Transform3D = view._to_ancestor(sk, holder)

		for i in (sk as Skeleton3D).get_bone_count():
			var at: Vector3 = to_holder * (sk as Skeleton3D).get_bone_global_pose(i).origin
			box = AABB(at, Vector3.ZERO) if first else box.expand(at)
			first = false

	if first:
		return view._model_bounds(holder, holder.find_children("*", "MeshInstance3D", true, false), true)

	return box.grow(maxf(box.size.x, maxf(box.size.y, box.size.z)) * 0.06)


func _cell_at(n: int, cols: int, rows: int, tilt: float) -> Vector3:
	return Vector3((float(n % cols) - float(cols - 1) * 0.5) * CELL, 0.0, (float(floori(float(n) / float(cols))) - float(rows - 1) * 0.5) * _row_step(tilt))


# Rows apart on the ground so each is CELL tall on screen: the camera looks down (90 - tilt) degrees, which shortens ground depth by cos(tilt).
func _row_step(tilt: float) -> float:
	return CELL / maxf(cos(deg_to_rad(tilt)), 0.2)

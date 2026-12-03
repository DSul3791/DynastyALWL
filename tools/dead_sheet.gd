extends SceneTree

# A contact sheet of dead animals as the game draws a carcass row on the ground (inventory_view _make_carcass: animal_view dead_body, else the
# hand-built body of carcass_look.gd): one labelled cell each, every body scaled to fill its cell, so a kind that draws another kind's body shows
# (3 Dec 2026, PR #2189: a trapped grouse laid down was drawn as a deer). The label says which path drew it and the body's real length.
# Offline, the real meshes and models, a sun and a sky (not the game light). Needs the renderer, so not --headless.
#   godot --path . --script res://tools/dead_sheet.gd -- --animal=grouse,frog,seal,deer --out=C:/temp/dead.png [--cols=5] [--px=320] [--tilt=35]
# --live: each kind standing alive, side on, as the game builds it (animal_view _make_for_species: its models.json model, a model flock, else
# the code-built body); the label says "model" or "code-built" (3 Dec 2026: Dave asked for every animal checked against what it should be).
# --animal=all: every kind in animal_view KIND_OF_SPECIES but the bandit and the goblin (people, not animals).
# --clips (with --live and one model kind): every clip in the model's file, each twice, with and without the row's "bone_offsets", held at
# --t= of the clip (0..1, default 0.3), its ground_clips lift applied, all at one scale so the poses compare (3 Dec 2026: the crow hovered with
# its wings half raised in Look and Look2; which clip stands, and do the offsets droop the wings?). --front: each faces the camera.
#   godot --path . --script res://tools/dead_sheet.gd -- --live --clips --animal=crow --cols=4 --tilt=15 --out=C:/temp/crow_clips.png

const AnimalViewScript := preload("res://src/client/animal_view.gd")
const CarcassLook := preload("res://src/client/carcass_look.gd")
const BoneOffsetsScript := preload("res://src/client/bone_offsets.gd")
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
	var clips: bool = false
	var at_t: float = 0.3
	var front: bool = false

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
		elif a == "--clips":
			clips = true
		elif a == "--front":
			front = true
		elif a.begins_with("--t="):
			at_t = clampf(float(a.trim_prefix("--t=")), 0.0, 1.0)
		elif a.begins_with("--tilt="):
			tilt = clampf(float(a.trim_prefix("--tilt=")), 0.0, 75.0)

	if kinds.size() == 1 and kinds[0] == "all":
		kinds = PackedStringArray()

		for number in AnimalViewScript.KIND_OF_SPECIES:
			if not (str(AnimalViewScript.KIND_OF_SPECIES[number]) in ["bandit", "goblin"]):
				kinds.append(str(AnimalViewScript.KIND_OF_SPECIES[number]))

	var view: Node3D = AnimalViewScript.new()   # in the tree, so a model's death clip pose is set as it would be in play
	var cells: Array = []   # --clips: [clip, offsets on] per cell

	if clips:
		root.add_child(view)   # built in the tree, as in play
		var number: Variant = AnimalViewScript.KIND_OF_SPECIES.find_key(kinds[0] if kinds.size() == 1 else "")
		var probe: Node3D = view._make_model(int(number), 0) if number != null else null

		if probe == null or not probe.has_meta("player"):
			printerr("dead_sheet --clips: give --live and one kind drawn by a models.json model with clips")
			quit(2)
			return

		var with_offsets: bool = view._model_rows().get(kinds[0], {}).has("bone_offsets")

		for clip in (probe.get_meta("player") as AnimationPlayer).get_animation_list():
			cells.append([str(clip), true])

			if with_offsets:
				cells.append([str(clip), false])

		probe.free()
		var one: String = kinds[0]
		kinds = PackedStringArray()

		for _cell in cells:
			kinds.append(one)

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

	if view.get_parent() != null:   # --clips built its probe in the tree (a plain move: reparent asks for a global transform before the viewport is in)
		view.get_parent().remove_child(view)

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

				if clips and body.has_meta("player"):
					path = "%s, offsets %s" % [cells[n][0], "on" if cells[n][1] else "off"]

				body.rotation.y = -PI * 0.5 if not front else PI   # side on: the animal faces -z, turned to face the left of the picture (--front: toward the camera, to see the wings from ahead)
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

		if clips and body.has_meta("player"):   # in the tree, so the clip and the bone modifiers are really applied (Lane A 3 Dec 2026: posed out of the tree, the bird stayed in its import pose)
			_hold_clip(view, body, kind, str(cells[n][0]), bool(cells[n][1]), at_t)

	for k in 4:
		await process_frame

	var same_fit: float = INF   # --clips: one scale for every cell, the largest pose fitting its cell

	if clips:
		for b in bodies:
			var span: Vector3 = _posed_skin_box(view, b[2]).size
			same_fit = minf(same_fit, CELL * 0.68 / maxf(maxf(maxf(span.x, span.z), span.y), 0.01))

	for b in bodies:
		var holder: Node3D = b[2]
		# The game's own measure (animal_view _model_bounds): a skinned model is measured by its posed bones, whose file can keep a centimetre
		# scale the mesh box never sees (3 Dec 2026: the bears, pronghorn and owl measured 1 cm, were drawn 80 times too big as a black spike).
		var meshes: Array = holder.find_children("*", "MeshInstance3D", true, false)
		var box: AABB = _flock_bounds(view, holder) if str(b[1]) == "model flock" else view._model_bounds(holder, meshes)

		if clips:   # the posed skin itself, each cell its own pose (Lane A 3 Dec 2026: the bones-and-bind box was the import pose's, the same 0.84 m for every clip)
			box = _posed_skin_box(view, holder)
		elif not meshes.is_empty():   # and the skin through its bind: the sheet draws the file's own pose, unanimated, and a crow's import pose has its wings spread past its bones
			box = box.merge(view._model_bounds(holder, meshes, true))
		var longest: float = maxf(box.size.x, box.size.z)
		var fit: float = CELL * (FILL if not live else 0.68) / maxf(maxf(longest, box.size.y), 0.01)   # live animals stand up: a little more room for the label in front   # the tallest side too: the elk's antlers stand higher than it is long
		if clips:
			fit = same_fit

		var centre: Vector3 = box.get_center()
		(b[3] as Node3D).position -= Vector3(centre.x, 0.0, centre.z)
		holder.scale = Vector3.ONE * fit
		print("dead_sheet: %s -> %s, %.2f m long, %.2f m high" % [b[0], b[1], longest, box.size.y])
		var label: Label3D = Label3D.new()
		label.text = "%s  (%s, %.1f m)" % [b[0], b[1], longest] if not clips else str(b[1])
		label.font_size = 36 if not clips else 30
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


# --clips: the model held in one clip at `at_t` of its length, the row's bone offsets on or off, lifted by the clip's ground_clips as in play.
func _hold_clip(view: Node3D, body: Node3D, kind: String, clip: String, offsets: bool, at_t: float) -> void:
	if not offsets:   # taken off the skeleton altogether, as a row without bone_offsets builds it
		for fix in body.find_children("*", "SkeletonModifier3D", true, false):
			if fix.get_script() == BoneOffsetsScript:
				fix.get_parent().remove_child(fix)
				fix.free()

	var player: AnimationPlayer = body.get_meta("player")
	player.play(clip)
	player.seek(player.get_animation(clip).length * at_t, true)
	player.speed_scale = 0.0   # held at that moment, still playing, so the mixer applies it every frame

	var row: Dictionary = view._model_rows().get(kind, {})

	if body.has_node("Rig"):
		(body.get_node("Rig") as Node3D).position.y = AnimalViewScript.ground_lift(row.get("ground_clips", {}), clip)


# --clips: the skin as drawn, in the holder's space: every vertex (every third of a big mesh) through its bones' posed transforms and binds,
# the way the GPU skins it, so a pose with its wings open measures wider than one with them folded.
func _posed_skin_box(view: Node3D, holder: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true

	for m in holder.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m
		var sk: Skeleton3D = mi.get_node_or_null(mi.skeleton) as Skeleton3D

		if mi.mesh == null or mi.skin == null or sk == null:
			if mi.mesh != null:
				var part: AABB = view._to_ancestor(mi, holder) * mi.get_aabb()
				box = part if first else box.merge(part)
				first = false

			continue

		var to_holder: Transform3D = view._to_ancestor(sk, holder)
		var binds: Array = []

		for b in mi.skin.get_bind_count():
			var bone_name: String = str(mi.skin.get_bind_name(b))
			var bone: int = sk.find_bone(bone_name) if bone_name != "" else mi.skin.get_bind_bone(b)
			binds.append(to_holder * sk.get_bone_global_pose(bone) * mi.skin.get_bind_pose(b) if bone >= 0 else to_holder)

		for s in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()

			if verts.is_empty() or bones.size() < verts.size():
				continue

			var per: int = floori(float(bones.size()) / float(verts.size()))
			var step: int = 1 if verts.size() < 6000 else 3

			for v in range(0, verts.size(), step):
				var at: Vector3 = Vector3.ZERO

				for k in per:
					var w: float = weights[v * per + k]
					var bind: int = bones[v * per + k]

					if w > 0.0 and bind < binds.size():
						at += ((binds[bind] as Transform3D) * verts[v]) * w

				box = AABB(at, Vector3.ZERO) if first else box.expand(at)
				first = false

	return box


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

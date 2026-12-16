extends SceneTree

# Size check (Dave 16 Dec 2026: "put a chicken and grouse side by side and make the grouse the same size"): how big each animal model is
# drawn by the game. Every model is built by the game's own animal view (src/client/animal_view.gd _make_model: sized by length_m), put in
# its graze clip (role 0, else the rest pose), and all its skinned vertices are posed on the CPU (as tools/ground_check.gd does for the feet).
#   godot --path . --script res://tools/size_check.gd -- --kinds=chicken,grouse,pheasant [--out=C:/DynastyLane/logs/<job>/size_check.txt]
# Needs a window (the mesh arrays): run without --headless. One line a model:
# "SIZE <kind> look <n> length_m <row> drawn: height <m> long <m> wide <m>"; then for each kind after the first, the length_m that draws it
# as tall as the first kind.

const AnimalView := preload("res://src/client/animal_view.gd")


func _init() -> void:
	var kinds: PackedStringArray = PackedStringArray(["chicken", "grouse", "pheasant"])
	var out: String = "user://size_check.txt"

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--kinds="):
			kinds = a.trim_prefix("--kinds=").split(",", false)
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")

	var view: Node3D = AnimalView.new()
	root.add_child(view)
	var rows: Dictionary = view._model_rows()
	var number_of: Dictionary = {}

	for n in AnimalView.KIND_OF_SPECIES:
		number_of[AnimalView.KIND_OF_SPECIES[n]] = int(n)

	var lines: PackedStringArray = PackedStringArray()
	var first_h: float = 0.0

	for kind in kinds:
		var model: Node3D = view._make_model(int(number_of.get(kind, -1)), 0) if number_of.has(kind) else null

		if model == null:
			lines.append("SIZE %s: not drawn from a model" % kind)
			continue

		root.add_child(model)
		model.global_position = Vector3.ZERO
		var player: AnimationPlayer = model.get_meta("player") if model.has_meta("player") else null
		var clip: String = str((player.get_meta("roles", {}) as Dictionary).get("0", "")) if player != null else ""

		if clip != "":
			player.play(clip)
			player.seek(0.0, true)
			player.speed_scale = 0.0

		await process_frame   # the skeleton takes the pose on its own update
		var box: AABB = _posed_box(model)
		var length_m: float = float((rows.get(kind, {}) as Dictionary).get("length_m", 0.0))
		lines.append("SIZE %s look 0 length_m %.2f drawn (%s): height %.3f long %.3f wide %.3f" % [kind, length_m, clip if clip != "" else "rest", box.size.y, maxf(box.size.x, box.size.z), minf(box.size.x, box.size.z)])

		if first_h <= 0.0:
			first_h = box.size.y
		elif box.size.y > 0.0001:
			lines.append("MATCH %s: length_m %.3f draws it as tall as %s" % [kind, length_m * first_h / box.size.y, kinds[0]])

		model.queue_free()

	var f: FileAccess = FileAccess.open(out, FileAccess.WRITE)

	if f != null:
		f.store_string("\n".join(lines) + "\n")
		f.close()

	print("\n".join(lines))
	quit()


# The world box of every mesh vertex of `model` as posed now (skinned vertices through their binds, as the GPU does).
func _posed_box(model: Node3D) -> AABB:
	var box: AABB = AABB()
	var started: bool = false

	for m in model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m

		if mi.mesh == null or not mi.visible:
			continue

		var sk: Skeleton3D = mi.get_node_or_null(mi.skeleton) as Skeleton3D
		var binds: Array = []

		if sk != null and mi.skin != null:
			for i in mi.skin.get_bind_count():
				var bone: int = mi.skin.get_bind_bone(i)

				if str(mi.skin.get_bind_name(i)) != "":
					bone = sk.find_bone(str(mi.skin.get_bind_name(i)))

				binds.append(sk.global_transform * sk.get_bone_global_pose(bone) * mi.skin.get_bind_pose(i) if bone >= 0 else Transform3D.IDENTITY)

		for s in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
			var per: int = int(float(bones.size()) / float(verts.size())) if not verts.is_empty() else 0

			for v in verts.size():
				var at: Vector3 = Vector3.ZERO

				if binds.is_empty() or per == 0:
					at = mi.global_transform * verts[v]
				else:
					for j in per:
						var w: float = weights[v * per + j]

						if w > 0.0:
							at += (binds[bones[v * per + j]] as Transform3D) * verts[v] * w

				if not started:
					box = AABB(at, Vector3.ZERO)
					started = true
				else:
					box = box.expand(at)

	return box

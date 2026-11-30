extends SceneTree

# The third body model, body_3 (Dave's Slayer Steve, Mesh_PlayerCharacter_SlayerSteve_01.glb, 28 Nov 2026), 1.45 m, the same 24 bones. His file holds 18 of his own clips
# ("he has his own custom picked moves"); every game clip his file lacks is body_1's, carried onto his rig ("transplant the moves into him", dynasty_body.gd _transplant).
# Checks: he is available and wears his own file; every game clip exists on him; his own swing, backward crawl and landing are used; the borrowed clips drive his own skeleton; in the idle, the
# borrowed run and the borrowed crouch his hands hang below his shoulders, his feet are on the ground and his head stays at his height.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_dynasty_body_3.gd
const Body := preload("res://src/client/character/dynasty_body.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const Generator := preload("res://src/client/character/body_generator.gd")

var _fails: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("FAIL ", what)


func _at(body: Node3D, bone: String) -> Vector3:
	var drawn: Dictionary = body.get_meta("drawn", {})

	if drawn.has(bone):
		return drawn[bone]

	var s: Skeleton3D = body.skeleton
	return (s.global_transform * s.get_bone_global_pose(s.find_bone(bone))).origin


func _watch(body: Node3D) -> void:
	var s: Skeleton3D = body.skeleton
	s.skeleton_updated.connect(func() -> void:
		var drawn: Dictionary = {}

		for i in range(s.get_bone_count()):
			drawn[s.get_bone_name(i)] = (s.global_transform * s.get_bone_global_pose(i)).origin

		body.set_meta("drawn", drawn))


func _pose(body: Node3D, clip: String, at: float) -> void:
	body.play(clip, 1.0, 0.0)
	body.animation_player.seek(at, true)
	await process_frame
	await process_frame


func _init() -> void:
	_check(BodyModels.has("body_3") and Body.available("body_3"), "body_3 is imported and usable (git lfs pull, then godot --import)")

	if _fails > 0:
		quit(1)
		return

	var him: Node3D = Body.new("body_3")
	root.add_child(him)
	_watch(him)
	_check(him.model == "body_3", "body_3 wears his own model (got %s)" % him.model)

	for clip in Body.CLIP_MAP:
		_check(him.animation_player.has_animation(clip), "body_3 has the game clip " + clip)

	# Recoloured brown and black (Dave 29 Nov 2026): he wears the recoloured texture, not the one painted in his glb.
	var worn: BaseMaterial3D = him.body_mesh.get_active_material(0) as BaseMaterial3D
	_check(worn != null and worn.albedo_texture != null and worn.albedo_texture.resource_path == BodyModels.albedo("body_3"), "he wears the brown and black texture (%s)" % (worn.albedo_texture.resource_path if worn != null and worn.albedo_texture != null else "none"))

	for clip in ["Idle_9", "Archery_Shot", "Thrust_Slash", "idle_torch", "walk_bow_drawn"]:
		_check(him.animation_player.has_animation(clip), "body_3 has " + clip)

	# His own moves where the game has one (Dave: "he has his own custom picked moves"): the swing is his sword slash cut to 0.7 s, the backward crawl his own
	# (0.97 s, not body_1's forward stride reversed), the landing his Regular_Jump's 0.6 s.
	_check(absf(him.animation_player.get_animation("swing").length - 0.7) < 0.01, "his swing is his slash, 0.7 s (%.2f)" % him.animation_player.get_animation("swing").length)
	_check(absf(him.animation_player.get_animation("crawl_back").length - him.animation_player.get_animation("Crawl_Backward_inplace").length) < 0.02, "his backward crawl is his own clip")
	_check(absf(him.animation_player.get_animation("land").length - 0.6) < 0.01, "his landing is his own jump's, 0.6 s")

	# The borrowed clips drive his own skeleton: every bone track of the run (body_1's RunFast) names a node of his file.
	var run: Animation = him.animation_player.get_animation("run")
	var holder: Node = him.animation_player.get_node(him.animation_player.root_node)
	var tracks: int = 0

	for t in range(run.get_track_count()):
		var path: String = String(run.track_get_path(t))

		if path.contains(":" + Body.P):
			tracks += 1
			_check(holder.get_node_or_null(NodePath(path.get_slice(":", 0))) == him.skeleton, "the run's track %s is on his skeleton" % path)

	_check(tracks >= 20, "the borrowed run moves his bones (%d tracks)" % tracks)

	for row in [["idle", 0.0], ["run", 0.3], ["walk", 0.3], ["crouch", 0.5], ["jog", 0.3]]:
		await _pose(him, str(row[0]), float(row[1]))
		var name: String = str(row[0])
		var hand: float = maxf(_at(him, "mixamorig_LeftHand").y, _at(him, "mixamorig_RightHand").y)
		var shoulder: float = minf(_at(him, "mixamorig_LeftArm").y, _at(him, "mixamorig_RightArm").y)
		var toe: float = minf(_at(him, "mixamorig_LeftToeBase").y, _at(him, "mixamorig_RightToeBase").y)
		var head: float = _at(him, "mixamorig_HeadTop_End").y
		_check(hand < shoulder, "%s: his hands are below his shoulders, not out in a T (hand %.2f, shoulder %.2f m)" % [name, hand, shoulder])
		_check(toe > -0.08 and toe < 0.2, "%s: a foot is on the ground (lowest toe %.2f m)" % [name, toe])
		_check(head > (0.7 if name == "crouch" else 1.15) and head < 1.65, "%s: his head is at his height (%.2f m)" % [name, head])

	# Shaped and dressed (the creator's sliders and skin): he still wears the brown and black texture on the shaped mesh.
	var shape: Dictionary = Generator.make_genome()
	shape["build"] = 0.6
	him.set_proportions(shape)
	Body.Shapes.wait()

	for n in range(4):
		await process_frame

	him.dress(shape["skin"], Color.BLACK, Color.BLACK)
	var dressed: BaseMaterial3D = him.body_mesh.get_active_material(0) as BaseMaterial3D
	_check(him.body_mesh.mesh.has_meta(Body.Shapes.SHAPED_KEY), "he wears the shaped copy of his mesh")
	_check(dressed != null and dressed.albedo_texture != null and dressed.albedo_texture.resource_path == BodyModels.albedo("body_3"), "shaped and dressed, he still wears the brown and black texture")
	him.queue_free()
	await process_frame
	print("dynasty body 3 tests: %d failures" % _fails)
	quit(1 if _fails > 0 else 0)

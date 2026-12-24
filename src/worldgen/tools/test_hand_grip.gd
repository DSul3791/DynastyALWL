extends SceneTree

# A held tool in the hand (BugsList 177, R-PLAYER-HELD-HAND, dynasty_grip.gd): Dave's body has no finger bones, so while a hand mount holds something drawn the
# hand is drawn as it is (CLOSED_LENGTH 1.0), the mount keeps the tool's size and turn, and the old ball fist is not drawn. A body without the modifier keeps the ball.
# QA #63, #193: the fingers close round the handle (the body mesh's fist shapes, dynasty_shapes.gd FISTS) and open again when nothing is held.
#   godot --headless --path . --script res://src/worldgen/tools/test_hand_grip.gd

const Grip := preload("res://src/client/character/dynasty_grip.gd")
const HeldItem := preload("res://src/client/held_item.gd")
const MyCharacter := preload("res://src/client/character/my_character.gd")
const DynastyBodyScript := preload("res://src/client/character/dynasty_body.gd")
const Generator := preload("res://src/client/character/body_generator.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	# The scale alone: the hand is drawn as it is whether it holds or not (R-PLAYER-HELD-HAND).
	check(Grip.closed_scale(0.0, 1, 2).is_equal_approx(Vector3.ONE), "an open hand is drawn as it is")
	var shut: Vector3 = Grip.closed_scale(1.0, 1, 2)
	check(is_equal_approx(shut.y, Grip.CLOSED_LENGTH) and is_equal_approx(shut.z, Grip.CLOSED_THICK) and is_equal_approx(shut.x, 1.0), "a holding hand is drawn as it is (%s)" % str(shut))

	# A mount with nothing on it holds nothing; a hidden tool neither.
	var mount: Marker3D = Marker3D.new()
	root.add_child(mount)
	check(not Grip.holds(mount), "an empty hand holds nothing")
	var thing: Node3D = Node3D.new()
	mount.add_child(thing)
	check(not Grip.holds(mount), "a thing carried in the palm (no grip fist on it, a kit) is not gripped")
	HeldItem.third_fist_on(thing, Color.WHITE)
	check(Grip.holds(mount), "a tool with its grip fist on it is gripped")
	thing.visible = false
	check(not Grip.holds(mount), "a hidden tool is not held")
	mount.queue_free()

	# A ball fist on a model whose holder has no Grip modifier stays a ball.
	var bare: Node3D = Node3D.new()
	var bare_mount: Marker3D = Marker3D.new()
	bare.add_child(bare_mount)
	root.add_child(bare)
	var stick: Node3D = Node3D.new()
	bare_mount.add_child(stick)
	check(HeldItem.third_fist_on(stick, Color.WHITE).mesh != null, "a body without its own closing hand keeps the ball fist")
	bare.queue_free()

	if not DynastyBodyScript.available():
		print("test_hand_grip: Dave's body is not imported here; the body checks are skipped")
		_done()
		return

	var avatar: Node3D = MyCharacter.make_avatar()
	var g: Dictionary = Generator.make_genome()
	g["hands"] = 1.0    # big hands on short arms: the hand bone's own scale (hands / arms) differs from the grip's, so the test can tell them apart
	g["arms"] = -1.0
	root.add_child(avatar)
	avatar.call("set_proportions", g)

	for _i in 3:
		await process_frame   # the first skeleton updates have run: the open hand is drawn
	var hand_mount: Marker3D = avatar.get("hand_mount_r")
	var wrist: Node3D = hand_mount.get_parent() as Node3D   # the BoneAttachment3D on the hand bone: it sits at the wrist and follows the drawn (modified) pose
	var grip: Node = avatar.get("grip")
	check(grip != null, "the body has its Grip modifier")

	if grip == null:
		_done()
		return

	check(int(grip._axes[0]) >= 0 and int(grip._thick[0]) >= 0 and int(grip._thick[0]) != int(grip._axes[0]), "the hand's length and palm axes are two different axes (%d, %d)" % [int(grip._axes[0]), int(grip._thick[0])])
	var left_mount: Marker3D = avatar.get("hand_mount_l")
	var left_wrist: Node3D = left_mount.get_parent() as Node3D
	var left_open: float = left_mount.global_position.distance_to(left_wrist.global_position)
	var open_scale: float = hand_mount.global_basis.get_scale().x
	var open_grip: float = hand_mount.global_position.distance_to(wrist.global_position)
	var skeleton: Skeleton3D = avatar.get("skeleton")
	var fore_at: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_RightForeArm"))).origin
	var along: Vector3 = (wrist.global_position - fore_at).normalized()
	var fingers: Vector3 = -hand_mount.global_basis.z.normalized()
	print("open hand: grip %.3f m from the wrist, the mount's fingers %.2f along the forearm, hand scale %.3f" % [open_grip, fingers.dot(along), float(avatar.call("hand_scale"))])
	check(fingers.dot(along) > 0.9, "the open mount's -Z points down the hand from the forearm (%.2f)" % fingers.dot(along))
	check(open_grip > 0.07 and open_grip < 0.16, "the open grip is about GRIP_FROM_WRIST_M (0.11 m, times the hand slider) from the wrist: %.3f m" % open_grip)
	var palm: Vector3 = (skeleton.global_basis * skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_RightHand")).basis).z.normalized()
	var on_palm: float = (hand_mount.global_position - wrist.global_position).dot(palm)
	var big: float = float(avatar.call("hand_scale"))   # this genome's big hands scale the offset too
	check(on_palm > 0.03 * big and on_palm < 0.07 * big, "the grip lies on the palm side of the hand (R-PLAYER-HELD-HAND): %.3f m off the hand's line, hand scale %.2f" % [on_palm, big])
	(hand_mount.get_parent() as BoneAttachment3D).on_skeleton_update()
	var early_open: Vector3 = hand_mount.global_basis.get_scale()   # read before the modifiers, as player_view.gd follow_hand does
	var tool: Node3D = HeldItem.look_tool_node("stone_knife")
	hand_mount.add_child(tool)
	HeldItem.third_hold(tool, "", "knife")
	var fist: MeshInstance3D = HeldItem.third_fist_on(tool, Color.WHITE)
	fist.visible = true
	check(fist.mesh == null, "on Dave's body the ball fist is not drawn: his own hand closes")

	await _ease_done()   # the hand eases closed over Grip.EASE_S of real time; headless frames can be far shorter than that

	var closed_grip: float = hand_mount.global_position.distance_to(wrist.global_position)
	check(absf(closed_grip - open_grip) < 0.005, "holding a knife the grip stays where the fingers meet the palm: %.3f m from the wrist, open %.3f m" % [closed_grip, open_grip])
	var held_scale: Vector3 = tool.global_basis.get_scale()
	check(absf(held_scale.x - open_scale) < 0.02 and absf(held_scale.y - open_scale) < 0.02 and absf(held_scale.z - open_scale) < 0.02, "and the knife keeps its size: its scale %s, open %.3f" % [str(held_scale), open_scale])
	# Read before the frame's modifiers ran (player_view.gd follow_hand moves the attachment to the clip's pose at once): the mount carries no hand scale there either.
	(hand_mount.get_parent() as BoneAttachment3D).on_skeleton_update()
	var early_scale: Vector3 = hand_mount.global_basis.get_scale()
	check(early_scale.distance_to(early_open) < 0.02, "read before the modifiers, the closed mount's scale %s is the open one's %s: a spear placed then is not squashed" % [str(early_scale), str(early_open)])
	# QA #63, #193: the fingers close round the handle (dynasty_shapes.gd FISTS), and the fist shape bends the fingers toward the palm, the thumb kept.
	var body_mesh: MeshInstance3D = avatar.get("body_mesh")
	var fist_r: int = body_mesh.find_blend_shape_by_name("fist_r")
	print("grip state: runs %d, closed %s, hands %s, grips %s, mounts ok %s, holds %s, closes %s, fist shapes %s, fist mesh is the body mesh %s, fist_r %d" % [int(grip.runs), str(grip.closed), str(grip._hands), str(grip._grips), str(grip._mounts[0] == hand_mount), str(Grip.holds(hand_mount)), str(Grip.closes), str(grip._fist_shapes), str(grip._fist_mesh == body_mesh), fist_r])
	check(fist_r >= 0 and body_mesh.find_blend_shape_by_name("fist_l") >= 0, "the body mesh has the fist shapes while a tool is held")

	if fist_r >= 0:
		check(body_mesh.get_blend_shape_value(fist_r) > 0.99, "holding the knife the right fist is closed (%.2f)" % body_mesh.get_blend_shape_value(fist_r))
		var am: ArrayMesh = body_mesh.mesh as ArrayMesh
		var base: PackedVector3Array = am.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var shaped: PackedVector3Array = am.surface_get_blend_shape_arrays(0)[fist_r][Mesh.ARRAY_VERTEX]
		var moved: int = 0
		var far: float = 0.0

		for v in range(base.size()):
			var d: float = base[v].distance_to(shaped[v])

			if d > 1e-5:
				moved += 1
				far = maxf(far, d)

		print("fist_r moves %d of %d vertices, at most %.4f mesh units" % [moved, base.size(), far])
		check(moved > 50 and moved * 10 < base.size(), "the right fist moves only the fingers (%d of %d vertices)" % [moved, base.size()])

	tool.queue_free()

	# The left hand closes on a torch's grip the same way.
	var torch: Node3D = Node3D.new()
	left_mount.add_child(torch)
	HeldItem.third_fist_on(torch, Color.WHITE)

	for _i in 30:
		await process_frame

	var left_closed: float = left_mount.global_position.distance_to(left_wrist.global_position)
	check(absf(left_closed - left_open) < 0.005, "the left hand the same: its grip %.3f m from the wrist, open %.3f m" % [left_closed, left_open])
	torch.queue_free()
	await _ease_done()

	var again: float = hand_mount.global_position.distance_to(wrist.global_position)
	check(absf(again - open_grip) < 0.005, "with nothing held the hand opens again: the grip %.3f m from the wrist, open %.3f m" % [again, open_grip])
	var open_mesh: MeshInstance3D = avatar.get("body_mesh")
	var open_fist: int = open_mesh.find_blend_shape_by_name("fist_r")
	check(open_fist < 0 or open_mesh.get_blend_shape_value(open_fist) < 0.01, "and the fingers open again")
	avatar.queue_free()
	_done()


# Frames and real time both: the grip eases by each frame's delta, so wait past EASE_S, then a few frames more for the skeleton to take it.
func _ease_done() -> void:
	await create_timer(Grip.EASE_S * 3.0).timeout

	for _i in 5:
		await process_frame


func _done() -> void:
	print("test_hand_grip: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)

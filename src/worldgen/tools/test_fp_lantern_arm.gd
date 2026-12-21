extends SceneTree

# First person, a carried lantern in the left hand (fp_lantern_arm.gd, owed from #2727): the left arm reaches so its fist holds the lantern's ring
# where the eye sees it, the hand points down, and the lantern is put in that fist. No lantern: the arm's pose is left alone.
#   godot --headless --path . --script res://src/worldgen/tools/test_fp_lantern_arm.gd

const Ragdoll := preload("res://src/client/ragdoll_body.gd")
const FpLanternArm := preload("res://src/client/character/fp_lantern_arm.gd")
const TailDrag := preload("res://src/client/tail_drag.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var holder: Node3D = Node3D.new()
	get_root().add_child(holder)
	var arms = Ragdoll.new(true)   # the arms rig (dynasty_arms.gd draws Dave's arms on these same bones)
	holder.add_child(arms)
	var mod = FpLanternArm.new()
	arms.skeleton.add_child(mod)
	var lantern: Node3D = Node3D.new()
	holder.add_child(lantern)
	await process_frame   # the root is in the tree only once the loop runs (Lane A on #2756: global transforms were empty before)
	var s: Skeleton3D = arms.skeleton
	var arm: int = s.find_bone("arm_l")
	var hand: int = s.find_bone("hand_l")
	var shoulder: Vector3 = s.global_transform * TailDrag.global_of(s, arm).origin
	var rest_arm: Quaternion = s.get_bone_pose_rotation(arm)

	mod._process_modification()
	check(s.get_bone_pose_rotation(arm).is_equal_approx(rest_arm), "no lantern: the arm is left as the clip has it")

	mod.lantern = lantern
	mod.ring = shoulder + Vector3(-0.05, -0.35, -0.3)   # out in front and below the shoulder, within the arm's reach
	mod.pole = Vector3(-0.6, -1.0, 0.2)
	mod._process_modification()
	var wrist: Vector3 = s.global_transform * TailDrag.global_of(s, hand).origin
	check(wrist.distance_to(mod.ring + Vector3.UP * FpLanternArm.WRIST_UP_M) < 0.01, "the wrist is over the ring (%s)" % str(wrist))
	check(lantern.global_position.distance_to(mod.ring) < 0.06 and lantern.global_position.y < wrist.y - 0.05, "the lantern hangs in the fist under the wrist, at the ring (%s, ring %s)" % [str(lantern.global_position), str(mod.ring)])

	# The game's case: the arms at their rest pose under the eye (0.3 m down, 0.22 m back, pitched 50 degrees, scale 0.85), the shoulder moved to
	# held_item.gd LANTERN_FP_SHOULDER and the ring at LANTERN_FP_REST (Lane A on #2756: unmoved, the shoulder was out of reach of any spot in view).
	var cam: Node3D = Node3D.new()
	holder.add_child(cam)
	arms.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(50.0)).scaled(Vector3.ONE * 0.85), Vector3(0.0, -0.3, 0.22))
	mod.camera = cam
	mod.rest = Vector3(-0.22, -0.05, -0.42)
	mod.pole_local = Vector3(-0.6, -1.0, 0.2)
	mod.shoulder_local = Vector3(-0.2, -0.18, -0.05)
	mod._process_modification()
	var moved: Vector3 = s.global_transform * TailDrag.global_of(s, arm).origin
	wrist = s.global_transform * TailDrag.global_of(s, hand).origin
	check(moved.distance_to(mod.shoulder_local) < 0.01, "the shoulder is moved where the ring is in reach (%s)" % str(moved))
	check(wrist.distance_to(mod.rest + Vector3.UP * FpLanternArm.WRIST_UP_M) < 0.01, "looking ahead, the wrist is over the ring in view (%s)" % str(wrist))
	check(lantern.global_position.distance_to(mod.rest) < 0.06, "looking ahead, the lantern is at the ring in view (%s)" % str(lantern.global_position))

	print("test_fp_lantern_arm: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(1 if failures > 0 else 0)

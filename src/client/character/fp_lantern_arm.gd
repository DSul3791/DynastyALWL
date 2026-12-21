extends SkeletonModifier3D

# First person, a hand lantern in the left hand (owed from #2727; Lane A on #2727: hung from the arms' resting hand it was below the view, so the
# arm was hidden and the camera held the lantern). Each frame, over whatever clip plays, the left upper arm and forearm turn (the two-bone reach of
# dynasty_log_arm.gd) so the wrist is WRIST_UP_M over `ring`, where the eye sees the lantern; the hand points down, so the fist is under the wrist;
# then the lantern (its ring is the model's origin) is put in that fist, so it hangs from the real hand. held_item.gd sets `lantern` each frame (and
# `camera`, `rest`, `pole_local` once) and clears `lantern` when there is none (the clip's pose stands). Drawing only. Made by held_item.gd under the arms' skeleton.

const LogArm := preload("res://src/client/character/dynasty_log_arm.gd")
const TailDrag := preload("res://src/client/tail_drag.gd")
const GRIP_L := Vector3(0.032, -0.10, -0.015)   # dynasty_arms.gd GRIP_AT["l"]: the closed left fingers, in the hand bone's frame
const WRIST_UP_M := 0.10                        # the wrist this far over the ring (the fingers hang under it)

var lantern: Node3D = null                      # the carried lantern (held_item.gd _off_model); null: no change
var ring: Vector3 = Vector3.INF                 # world: where the lantern's ring should be
var pole: Vector3 = Vector3.DOWN                # world: the elbow bends toward this
var camera: Node3D = null                       # set: `ring` and `pole` are read here from rest/pole_local each update, so they never lag the view a frame
var rest: Vector3 = Vector3.ZERO                # camera-local ring spot (held_item.gd LANTERN_FP_REST)
var pole_local: Vector3 = Vector3.DOWN          # camera-local elbow pole
var shoulder_local: Vector3 = Vector3.INF       # camera-local: the left shoulder is moved here first (the arms' rest pose puts it 0.35 m behind the eye,
                                                # out of reach of any spot in view: Lane A on #2756 saw the lantern below the view looking ahead). INF: not moved
var _ids: Array = []


func _process_modification() -> void:
	var s: Skeleton3D = get_skeleton()
	if camera != null and is_instance_valid(camera) and camera.is_inside_tree():
		ring = camera.global_transform * rest
		pole = camera.global_basis * pole_local

	if s == null or lantern == null or not is_instance_valid(lantern) or not lantern.is_inside_tree() or ring == Vector3.INF:
		return

	if _ids.is_empty():
		_ids = [s.find_bone("arm_l"), s.find_bone("forearm_l"), s.find_bone("hand_l")]

	if _ids.has(-1):
		return

	var to_skel: Transform3D = s.global_transform.affine_inverse()

	if camera != null and shoulder_local != Vector3.INF and camera.is_inside_tree():
		var parent: int = s.get_bone_parent(int(_ids[0]))
		var parent_g: Transform3D = TailDrag.global_of(s, parent) if parent >= 0 else Transform3D.IDENTITY
		s.set_bone_pose_position(int(_ids[0]), parent_g.affine_inverse() * (to_skel * (camera.global_transform * shoulder_local)))

	LogArm.reach(s, int(_ids[0]), int(_ids[1]), int(_ids[2]), to_skel * (ring + Vector3.UP * WRIST_UP_M), (to_skel.basis * pole).normalized(), 1.0)
	var hand_g: Transform3D = TailDrag.global_of(s, int(_ids[2]))
	LogArm._aim(s, int(_ids[2]), hand_g, hand_g.basis * Vector3.DOWN, (to_skel.basis * Vector3.DOWN).normalized(), 1.0)   # the hand bone's -Y (wrist to fingers) points down
	lantern.global_position = s.global_transform * (TailDrag.global_of(s, int(_ids[2])) * GRIP_L)

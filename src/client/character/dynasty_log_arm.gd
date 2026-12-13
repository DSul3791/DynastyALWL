extends SkeletonModifier3D

# The right arm holds the log on the shoulder (QA #143, DungeonMaster 13 Dec 2026: "nothing holding it onto your shoulder, no arm to hold it there").
# While the body shows a shoulder log (dynasty_body.gd set_shoulder_log) the upper arm and forearm are turned, over whatever clip plays (idle, walk,
# run, jump), so the right hand rests on the log in front of the shoulder, the elbow down and forward. Two-bone reach in the skeleton's own space;
# the hand keeps the clip's turn. Eases in and out over EASE_S. Drawing only. Made by dynasty_body.gd under the skeleton, after the other modifiers.

const TailDrag := preload("res://src/client/tail_drag.gd")   # global_of: a bone's skeleton-space pose from the local poses written so far
const P := "mixamorig_"
const EASE_S := 0.2
# Where the hand rests, in the shoulder log's own frame (dynasty_body.gd _log.position: Spine2's frame, centimetres, right is -X, front +Z):
# on top of the log a little in front of the shoulder. And the way the elbow points (down, a little out and forward).
const HAND_AT := Vector3(-17.0, 34.0, 22.0)
const ELBOW_TOWARD := Vector3(-0.3, -1.0, 0.4)

var body: Node3D
var weight: float = 0.0
var _ids: Array = []     # Spine2, RightArm, RightForeArm, RightHand; found on the first update


func _process_modification_with_delta(delta: float) -> void:
	var s: Skeleton3D = get_skeleton()

	if s == null or body == null or not is_instance_valid(body):
		return

	var log_node: Node3D = body.get("_log") as Node3D
	weight = move_toward(weight, 1.0 if log_node != null and log_node.visible else 0.0, delta / EASE_S)

	if weight <= 0.0:
		return

	if _ids.is_empty():
		for bone_name in ["Spine2", "RightArm", "RightForeArm", "RightHand"]:
			_ids.append(s.find_bone(P + str(bone_name)))

	if _ids.has(-1):
		return

	reach(s, int(_ids[1]), int(_ids[2]), int(_ids[3]), TailDrag.global_of(s, int(_ids[0])) * HAND_AT, ELBOW_TOWARD, weight)


# Turn `upper` and `lower` so the end of `lower` (the start of `tip`) goes to `target` (skeleton space), the elbow bent toward `pole`; `w` blends from the clip's pose.
static func reach(s: Skeleton3D, upper: int, lower: int, tip: int, target: Vector3, pole: Vector3, w: float) -> void:
	var shoulder_g: Transform3D = TailDrag.global_of(s, upper)
	var elbow_g: Transform3D = TailDrag.global_of(s, lower)
	var hand_at: Vector3 = TailDrag.global_of(s, tip).origin
	var a: float = shoulder_g.origin.distance_to(elbow_g.origin)
	var b: float = elbow_g.origin.distance_to(hand_at)
	var to: Vector3 = target - shoulder_g.origin

	if a < 0.001 or b < 0.001 or to.length() < 0.001:
		return

	var d: float = clampf(to.length(), absf(a - b) + 0.001, a + b - 0.001)
	var u: Vector3 = to.normalized()
	var side: Vector3 = pole - u * pole.dot(u)

	if side.length() < 0.001:
		return

	var cos_a: float = clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var elbow: Vector3 = shoulder_g.origin + u * a * cos_a + side.normalized() * a * sqrt(1.0 - cos_a * cos_a)
	_aim(s, upper, shoulder_g, elbow_g.origin - shoulder_g.origin, elbow - shoulder_g.origin, w)
	var lower_g: Transform3D = TailDrag.global_of(s, lower)
	_aim(s, lower, lower_g, TailDrag.global_of(s, tip).origin - lower_g.origin, shoulder_g.origin + u * d - lower_g.origin, w)


# Turn `bone` (global `g`) so its child direction `from` points along `to`, blended by `w`, written as the bone's local rotation.
static func _aim(s: Skeleton3D, bone: int, g: Transform3D, from: Vector3, to: Vector3, w: float) -> void:
	if from.length() < 0.001 or to.length() < 0.001:
		return

	var turn: Quaternion = Quaternion.IDENTITY.slerp(Quaternion(from.normalized(), to.normalized()), w)
	var parent: int = s.get_bone_parent(bone)
	var parent_turn: Quaternion = TailDrag.global_of(s, parent).basis.get_rotation_quaternion() if parent >= 0 else Quaternion.IDENTITY
	s.set_bone_pose_rotation(bone, (parent_turn.inverse() * turn * g.basis.get_rotation_quaternion()).normalized())

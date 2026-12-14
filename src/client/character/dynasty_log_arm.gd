extends SkeletonModifier3D

# The shoulder log and the right arm that holds it (QA #143, DungeonMaster 13 Dec 2026: "nothing holding it onto your shoulder, no arm to hold it there").
# While the body shows a shoulder log (dynasty_body.gd set_shoulder_log), each frame, over whatever clip plays (idle, walk, run, jump):
#   - the log lies on the right shoulder, along the body's front (front end a little down), placed in the body's own axes from the rest skeleton (head
#     over hips, right shoulder from left), not in Spine2's turned frame (Lane A 13 Dec: the log ran through the head); it sits low and out on the
#     shoulder, so its inner side clears the head (Lane A round 2: a log over the shoulder joint hid the whole head);
#   - the right upper arm and forearm turn (two-bone reach) so the wrist is at the log's outer side in front of the shoulder, the elbow down and
#     forward, and the hand turns in over the log's top (Lane A round 2: the wrist sent to the log's top lifted the arm straight up, the hand open above).
# Eases in and out over EASE_S. Drawing only. Made by dynasty_body.gd under the skeleton, kept last of the modifiers (set_proportions).

const TailDrag := preload("res://src/client/tail_drag.gd")   # global_of: a bone's skeleton-space pose from the local poses written so far
const P := "mixamorig_"
const EASE_S := 0.2
# Skeleton units are centimetres. The log's middle: LOG_UP_RADII of its radius plus LOG_UP_CM over the shoulder joint, LOG_OUT_CM outward (away from the head).
const LOG_UP_RADII := 0.8
const LOG_UP_CM := 2.0
const LOG_OUT_CM := 7.0
const LOG_TILT := 0.14          # radians, the front end down
const HAND_FWD_CM := 22.0       # the wrist at the log this far in front of the shoulder
const HAND_OUT_CM := 3.0        # and this far out from the log's outer side (the hand's thickness)
const SECOND_OUT := 2.1         # a second log beside the first: radii outward, and 0.4 radii lower
const BONES := ["Spine2", "RightArm", "RightForeArm", "RightHand", "Hips", "Head", "LeftArm"]
const HAND_OVER := Vector2(0.9, 0.4)   # the hand's own line (wrist to fingers): inward and a little up, over the log's top (right and up parts; Lane A round 3: 0.7/0.7 still read as raised)

var body: Node3D
var weight: float = 0.0
var target: Vector3 = Vector3.INF   # where the wrist was sent this frame (skeleton space; for the test)
var _ids: Dictionary = {}           # bone name -> index, found on the first update
var _axes: Array = []               # the body's right, up and front in skeleton space (from the rest pose)


func _process_modification_with_delta(delta: float) -> void:
	var s: Skeleton3D = get_skeleton()

	if s == null or body == null or not is_instance_valid(body):
		return

	var log_node: MeshInstance3D = body.get("_log") as MeshInstance3D
	weight = move_toward(weight, 1.0 if log_node != null and log_node.visible else 0.0, delta / EASE_S)

	if weight <= 0.0 or log_node == null:
		return

	if _ids.is_empty():
		for bone_name in BONES:
			_ids[bone_name] = s.find_bone(P + str(bone_name))

		if not _ids.values().has(-1):
			var rest_up: Vector3 = (_rest(s, "Head") - _rest(s, "Hips")).normalized()
			var rest_right: Vector3 = (_rest(s, "RightArm") - _rest(s, "LeftArm")).normalized()
			var rest_front: Vector3 = rest_up.cross(rest_right).normalized()
			_axes = [rest_front.cross(rest_up).normalized(), rest_up, rest_front]

	if _ids.values().has(-1) or _axes.is_empty():
		return

	var right: Vector3 = _axes[0]
	var up: Vector3 = _axes[1]
	var front: Vector3 = _axes[2]
	var cyl: CylinderMesh = log_node.mesh as CylinderMesh
	var r: float = (cyl.bottom_radius if cyl != null else 0.14) * 100.0
	var shoulder: Vector3 = TailDrag.global_of(s, int(_ids["RightArm"])).origin
	var middle: Vector3 = shoulder + up * (r * LOG_UP_RADII + LOG_UP_CM) + right * LOG_OUT_CM
	var along: Vector3 = (front * cos(LOG_TILT) - up * sin(LOG_TILT)).normalized()
	var turn: Basis = Basis(right * 100.0, along * 100.0, right.cross(along) * 100.0)   # the mesh in metres, the skeleton in centimetres
	var to_spine: Transform3D = TailDrag.global_of(s, int(_ids["Spine2"])).affine_inverse()   # the logs hang on Spine2's attachment (dynasty_body.gd)
	log_node.transform = to_spine * Transform3D(turn, middle)
	var second: MeshInstance3D = body.get("_log_two") as MeshInstance3D

	if second != null and second.visible:
		second.transform = to_spine * Transform3D(turn, middle + right * r * SECOND_OUT - up * r * 0.4)

	target = middle + front * HAND_FWD_CM + right * (r + HAND_OUT_CM)
	reach(s, int(_ids["RightArm"]), int(_ids["RightForeArm"]), int(_ids["RightHand"]), target, -up + front * 0.5 + right * 0.3, weight)
	var hand: int = int(_ids["RightHand"])
	var hand_g: Transform3D = TailDrag.global_of(s, hand)
	_aim(s, hand, hand_g, hand_g.basis.y, -right * HAND_OVER.x + up * HAND_OVER.y, weight)   # Mixamo: a bone's +Y runs to its child (wrist to fingers)


func _rest(s: Skeleton3D, bone_name: String) -> Vector3:
	return TailDrag.global_of(s, int(_ids[bone_name]), true).origin


# Turn `upper` and `lower` so the end of `lower` (the start of `tip`) goes to `to_where` (skeleton space), the elbow bent toward `pole`; `w` blends from the clip's pose.
static func reach(s: Skeleton3D, upper: int, lower: int, tip: int, to_where: Vector3, pole: Vector3, w: float) -> void:
	var shoulder_g: Transform3D = TailDrag.global_of(s, upper)
	var elbow_g: Transform3D = TailDrag.global_of(s, lower)
	var hand_at: Vector3 = TailDrag.global_of(s, tip).origin
	var a: float = shoulder_g.origin.distance_to(elbow_g.origin)
	var b: float = elbow_g.origin.distance_to(hand_at)
	var to: Vector3 = to_where - shoulder_g.origin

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

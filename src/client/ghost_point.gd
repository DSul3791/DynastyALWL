extends SkeletonModifier3D

# A ruin's ghost points (Dave 6 Dec 2026: "its always spooky but effective when a ghost just points at something it wants you to investigate";
# docs/design/categories/GHOSTS.md). The server stops a leading ghost near its cache in state POINT, facing it (server_ruins.gd); npc_view.gd
# sets `dir_world` (its heading, tipped down at the ground over the cache) and `want` (1 while it points). After the clip is applied each frame
# the right upper arm and forearm are each turned so they lie along that line, eased in and out by `weight`. Any rig with the game's
# Mixamo arm bones works: the turn is made in the skeleton's frame from where the next bone actually is, never from the bones' own axes.

const P := "mixamorig_"
const RAISE_S := 1.4      # weight per second: the arm comes up in about 0.7 s and goes down as fast

var dir_world: Vector3 = Vector3.FORWARD
var want: float = 0.0
var weight: float = 0.0
var _chain: Array = []    # [bone, the bone it points at] from the shoulder out


# False (and nothing is posed) when the skeleton lacks the arm bones.
func setup(sk: Skeleton3D) -> bool:
	_chain.clear()

	for pair in [["RightArm", "RightForeArm"], ["RightForeArm", "RightHand"]]:
		var bone: int = sk.find_bone(P + str(pair[0]))
		var child: int = sk.find_bone(P + str(pair[1]))

		if bone < 0 or child < 0:
			_chain.clear()
			return false

		_chain.append([bone, child])

	return true


func steer(delta: float) -> void:
	weight = move_toward(weight, want, RAISE_S * delta)


func _process_modification_with_delta(_delta: float) -> void:
	var sk: Skeleton3D = get_skeleton()

	if sk == null or weight <= 0.001 or _chain.is_empty() or dir_world.length() < 0.001:
		return

	var aim: Vector3 = (sk.global_transform.basis.orthonormalized().inverse() * dir_world).normalized()

	for pair in _chain:
		var bone: int = int(pair[0])
		var at: Transform3D = sk.get_bone_global_pose(bone)
		var along: Vector3 = sk.get_bone_global_pose(int(pair[1])).origin - at.origin

		if along.length() < 0.00001:
			continue

		var turn: Quaternion = Quaternion.IDENTITY.slerp(Quaternion(along.normalized(), aim), weight)
		var parent: int = sk.get_bone_parent(bone)
		var above: Basis = sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
		sk.set_bone_pose_rotation(bone, (above.inverse() * (Basis(turn) * at.basis.orthonormalized())).get_rotation_quaternion())

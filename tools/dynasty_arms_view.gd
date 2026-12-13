extends Node3D

# The Dynasty first-person arms (src/client/character/dynasty_arms.gd) for tools/shot_node.gd (Kathleen): the arms hanging from the middle of the shoulders at the origin, playing a clip, a stick in the right hand.
#   godot --path . --script res://tools/shot_node.gd -- --script=res://tools/dynasty_arms_view.gd --clip=swing_fp --at=0.5 --hold --out=C:/temp/arms.png --height=1.2 --pitch=-15
# --clip= idle swing_fp jab throw use; --at= seconds into it; --hold puts a 0.7 m stick in the closed right hand and pitches the arms forward, as the game holds a tool. A dummy box fixes the camera's centre (the skinned bounds are not meaningful).

const Arms := preload("res://src/client/character/dynasty_arms.gd")
const HeldItem := preload("res://src/client/held_item.gd")


func _init() -> void:
	var clip: String = "idle"
	var at: float = 0.0
	var hold: bool = false

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clip="):
			clip = a.trim_prefix("--clip=")
		elif a.begins_with("--at="):
			at = float(a.trim_prefix("--at="))
		elif a == "--hold":
			hold = true

	var arms: Node3D = Arms.new()
	arms.position = Vector3(0.0, 0.7, 0.0)
	add_child(arms)
	arms.play(clip, 1.0, 0.0)
	arms.animation_player.seek(at, true)
	arms.animation_player.speed_scale = 0.0
	var marker: MeshInstance3D = MeshInstance3D.new()
	marker.mesh = BoxMesh.new()
	(marker.mesh as BoxMesh).size = Vector3(0.9, 0.9, 0.5)
	marker.position = Vector3(0.0, 0.45, 0.0)
	marker.visible = false
	add_child(marker)

	if hold:
		arms.rotation.x = deg_to_rad(HeldItem.REST_PITCH_DEG)   # the arms pitched forward as the game holds them (held_item.gd arms_transform): the fingers 40 degrees below level
		var stick: MeshInstance3D = MeshInstance3D.new()
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.016
		cyl.bottom_radius = 0.018
		cyl.height = 0.7
		stick.mesh = cyl
		var wood: StandardMaterial3D = StandardMaterial3D.new()
		wood.albedo_color = Color(0.45, 0.30, 0.16)
		stick.material_override = wood
		stick.name = "Stick"
		arms.hand_mount_r.add_child(stick)
		_arms = arms
		_stick = stick


var _arms: Node3D
var _stick: MeshInstance3D
var _frames: int = 0


# Placed as held_item.gd _mount_model places a tool in the fist (handle across the palm, the grip 5 cm from the handle's end), a frame after the arms are in
# the tree; prints the numbers that prove it (Lane A 13 Dec: the pictures alone could not show whether the fist shape and the fist point were used).
func _process(_delta: float) -> void:
	_frames += 1

	if _arms == null or (_frames != 2 and _frames != 10):
		return

	if _frames == 2:
		var turn: Basis = Arms.handle_turn()
		_stick.basis = turn
		_stick.position = _arms.fist_in_mount() + turn * Vector3(0.0, 0.3, 0.0)
		_arms.set_grip(false, true, true)

	var r: MeshInstance3D = _arms.skeleton.get_node_or_null("Dynasty_r") as MeshInstance3D
	var line: String = "ARMS_VIEW frame %d: Dynasty_r %s" % [_frames, r != null]

	if r != null and r.mesh != null:
		var mesh: ArrayMesh = r.mesh as ArrayMesh
		var shapes: Array = []
		var base: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var blends: Array = mesh.surface_get_blend_shape_arrays(0)

		for k in mesh.get_blend_shape_count():
			var moved: float = 0.0
			var bv: PackedVector3Array = blends[k][Mesh.ARRAY_VERTEX] if k < blends.size() else PackedVector3Array()

			for i in mini(bv.size(), base.size()):
				moved = maxf(moved, bv[i].distance_to(base[i]))

			shapes.append("%s=%.2f (most moved %.1f cm)" % [mesh.get_blend_shape_name(k), r.get_blend_shape_value(k), moved * 100.0])

		line += " shapes %s" % [shapes]

	line += " fist_in_mount %s stick at %s" % [_arms.fist_in_mount(), _stick.position]
	print(line)

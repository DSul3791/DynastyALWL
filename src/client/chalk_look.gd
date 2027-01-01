extends RefCounted

# The town's drop-off square (Dave 30 Dec 2026: "the drop off area should be about 5m by 5m with a white chalk like line around it. it
# should also be square"; design/TOWN_ROOT_CAUSES_PLAN.md R6): four thin white lines on the ground, the square's edge. Drawn for the
# structures.json look "chalk_square"; its size is the structure's footprint.

const LINE_W := 0.08     # the chalk line's width, metres
const LINE_H := 0.012    # just over the ground, under the feet
const CHALK := Color(0.93, 0.93, 0.9)


static func square(size: Vector2) -> Node3D:
	var root := Node3D.new()
	root.name = "ChalkSquare"
	var mat := StandardMaterial3D.new()
	mat.albedo_color = CHALK
	mat.roughness = 1.0
	var hx: float = size.x * 0.5
	var hz: float = size.y * 0.5

	for side in [[Vector3(0.0, 0.0, -hz), Vector3(size.x + LINE_W, LINE_H, LINE_W)], [Vector3(0.0, 0.0, hz), Vector3(size.x + LINE_W, LINE_H, LINE_W)],
			[Vector3(-hx, 0.0, 0.0), Vector3(LINE_W, LINE_H, size.y)], [Vector3(hx, 0.0, 0.0), Vector3(LINE_W, LINE_H, size.y)]]:
		var mesh := BoxMesh.new()
		mesh.size = side[1]
		mesh.material = mat
		var line := MeshInstance3D.new()
		line.mesh = mesh
		line.position = (side[0] as Vector3) + Vector3(0.0, LINE_H * 0.5, 0.0)
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(line)

	return root

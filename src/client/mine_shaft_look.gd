extends RefCounted

# How a Mine shaft section is drawn (Dave 4 Dec 2026; src/shared/mine_shaft.gd for its frame: origin at the middle of its back floor, +X along it,
# +Y up, +Z across). Open, it is the green see-through guide box ("basically a green translucent box in the shape of the mine shaft that slightly
# changes the colour of the material you need to excavate": the ground seen through it is tinted green). Done, two timber sets (posts and a cap)
# stand near its ends against the walls and the roof, clear of the middle where people walk. Neither has a solid: the guide must not stop a
# swing or a ray reaching the ground inside it. shortcut: the dug floor is the floor (no boards); revisit if Dave wants planks.

const MineShaft := preload("res://src/shared/mine_shaft.gd")
const GUIDE := Color(0.25, 0.95, 0.35, 0.22)
const WOOD := Color("#7a5a35")
const POST_M := 0.2
const SET_IN_M := 0.3    # each timber set this far in from its end of the section


static func build(cfg: Dictionary, done: bool) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "MineShaft"
	var l: float = MineShaft.len_m(cfg)
	var h: float = MineShaft.h_m(cfg)
	var w: float = MineShaft.w_m(cfg)

	if not done:
		var box: MeshInstance3D = MeshInstance3D.new()
		var mesh: BoxMesh = BoxMesh.new()
		mesh.size = Vector3(l, h, w)
		box.mesh = mesh
		box.position = Vector3(l * 0.5, h * 0.5, 0.0)
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.albedo_color = GUIDE
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = false
		box.material_override = m
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(box)
		return root

	var wood: StandardMaterial3D = StandardMaterial3D.new()
	wood.albedo_color = WOOD
	wood.roughness = 0.95

	for x in [SET_IN_M, l - SET_IN_M]:
		for side in [-1.0, 1.0]:
			root.add_child(_beam(Vector3(POST_M, h - POST_M, POST_M), Vector3(x, (h - POST_M) * 0.5, side * (w * 0.5 - POST_M * 0.5)), wood))

		root.add_child(_beam(Vector3(POST_M, POST_M, w), Vector3(x, h - POST_M * 0.5, 0.0), wood))   # the cap across the roof

	return root


static func _beam(size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = at
	mi.material_override = mat
	return mi

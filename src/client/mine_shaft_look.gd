extends RefCounted

# How a Mine shaft section is drawn (Dave 4 Dec 2026; src/shared/mine_shaft.gd for its frame: origin at the middle of its back floor, +X along it,
# +Y up, +Z across). Open, it is the green see-through guide box ("basically a green translucent box in the shape of the mine shaft that slightly
# changes the colour of the material you need to excavate": the ground seen through it is tinted green). Done, two timber sets (two posts and a cap beam)
# stand at its ends against the walls and the roof, clear of the middle where people walk, with lagging, sills and a board walk. Neither has a
# solid: the guide must not stop a swing or a ray reaching the ground inside it.

const MineShaft := preload("res://src/shared/mine_shaft.gd")
const GUIDE := Color(0.25, 0.95, 0.35, 0.22)
const PieceLook := preload("res://src/client/piece_look.gd")
const POST_M := 0.26     # stout squared posts (Lane A sheet, 4 Dec 2026: 0.2 read thin)
const CAP_M := 0.28
const SILL_M := 0.14
const SET_IN_M := 0.2    # each timber set this far in from its end of the section: the cap at the mouth frames it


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

	# Done: the game's own squared-timber and board textures (PieceLook, as a Beam and a floor are drawn). A set at each end: two stout posts
	# standing on the floor against the walls and a cap beam across them on every set, a little wider than the posts and proud of the lagging, so
	# each set reads as a frame (Lane A sheet, 4 Dec 2026: the boards read as resting on the posts, the far pair short and hanging); lagging
	# boards from cap to cap against the roof; sills along the walls between the posts and a board walk on the floor (Dave's "proper floor").
	# The rough walls are the ground itself, cut to shape at the finish.
	PieceLook._materials()
	var frame: StandardMaterial3D = PieceLook._frame
	var boards: StandardMaterial3D = PieceLook._planks
	var side_z: float = w * 0.5 - POST_M * 0.5 - 0.04
	var post_h: float = h - CAP_M

	for x in [SET_IN_M, l - SET_IN_M]:
		for side in [-1.0, 1.0]:
			PieceLook._box(root, Vector3(POST_M, post_h + 0.1, POST_M), Vector3(x, (post_h - 0.1) * 0.5, side * side_z), frame)   # floor to cap, 0.1 m into the floor

		PieceLook._box(root, Vector3(POST_M + 0.06, CAP_M, w + 0.1), Vector3(x, post_h + CAP_M * 0.5, 0.0), frame)   # the cap beam over both posts

	var lag_from: float = SET_IN_M - (POST_M + 0.06) * 0.5
	var lag_len: float = l - 2.0 * lag_from

	for k in 5:
		PieceLook._box(root, Vector3(lag_len, 0.05, 0.34), Vector3(l * 0.5, h + 0.025, -0.76 + 0.38 * float(k)), boards)   # lagging over the caps, against the roof

	for side in [-1.0, 1.0]:
		PieceLook._box(root, Vector3(l - 2.0 * SET_IN_M - POST_M, SILL_M, 0.18), Vector3(l * 0.5, SILL_M * 0.5, side * side_z), frame)   # a sill between the posts

	for k in 3:
		PieceLook._box(root, Vector3(l - 0.05, 0.04, 0.3), Vector3(l * 0.5, 0.02, -0.34 + 0.34 * float(k)), boards)   # the board walk

	return root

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
const ROOF_BOARDS := 7
const SET_IN_M := 0.45   # each timber set this far in from its end of the section, where the cut's floor is flat (Lane A 50d3776b: at 0.2 m the
                         # posts stood on the rounded end of the cut and looked short and slanted)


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
	# boards closing the roof; sills along the walls between the posts and a board walk on the floor (Dave's "proper floor"), all fitted to the
	# ground as drawn (Fit). The rough walls are the ground itself, cut to shape at the finish.
	PieceLook._materials()
	var frame: StandardMaterial3D = PieceLook._frame
	var boards: StandardMaterial3D = PieceLook._planks
	var side_z: float = w * 0.5 - POST_M * 0.5 - 0.1   # a hand in from the wall: the cut's wall bulges in a little at the floor
	var post_h: float = h - CAP_M

	var fit: Fit = Fit.new()
	fit.name = "Fit"
	root.add_child(fit)

	for x in [SET_IN_M, l - SET_IN_M]:
		for side in [-1.0, 1.0]:
			var post: MeshInstance3D = _piece(root, Vector3(POST_M, post_h + 0.1, POST_M), Vector3(x, (post_h - 0.1) * 0.5, side * side_z), frame)   # floor to cap
			fit.posts.append([post, post_h])

		PieceLook._box(root, Vector3(POST_M + 0.06, CAP_M, w + 0.1), Vector3(x, post_h + CAP_M * 0.5, 0.0), frame)   # the cap beam over both posts

	# The roof boards close the top from wall to wall and end to end, a little past the walls (the cut reaches 0.4 m past them): with no rock
	# over a section the inside still shows a boarded roof, not sky (coordinator, 4 Dec 2026).
	for k in ROOF_BOARDS:
		var across: float = (w + 0.6) / float(ROOF_BOARDS)
		PieceLook._box(root, Vector3(l, 0.05, across - 0.01), Vector3(l * 0.5, h + 0.025, -(w + 0.6) * 0.5 + across * (float(k) + 0.5)), boards)

	for x in [-0.2, l + 0.2]:   # a board across each end over the cut's 0.4 m past it (Lane A 50d3776b: sky at the roof's ends); the next section's lies beside it
		PieceLook._box(root, Vector3(0.4, 0.05, w + 0.6), Vector3(x, h + 0.075, 0.0), boards)

	for side in [-1.0, 1.0]:
		var sill: MeshInstance3D = _piece(root, Vector3(l - 2.0 * SET_IN_M - POST_M, SILL_M, 0.18), Vector3(l * 0.5, SILL_M * 0.5, side * side_z), frame)   # a sill between the posts
		fit.lay.append([sill, SILL_M * 0.5])

	for k in 3:
		var walk: MeshInstance3D = _piece(root, Vector3(l - 0.05, 0.04, 0.3), Vector3(l * 0.5, 0.02, -0.34 + 0.34 * float(k)), boards)   # the board walk
		fit.lay.append([walk, 0.02])

	return root


static func _piece(parent: Node3D, size: Vector3, at: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: BoxMesh = BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh


# Fits the timbers to the ground as it is really drawn (Lane A inside views, 4 Dec 2026: the ground is 1 m voxels, so the cut's floor is rough
# and rises by the walls, and posts drawn to the box's floor hung in the air or were sliced into wedges): a ray straight down under each post
# from just under its cap, and under each sill and walk board, finds the ground; a post then runs from its cap to it (0.1 m into it), a sill
# or board lies on it. Tried every half second for 20 s, as the ground's collision comes in and after the finish cut reaches it; a post with
# no ground under it (none loaded yet) keeps its drawn length.
class Fit extends Node3D:
	var posts: Array = []   # [post mesh, its top's height in the section]
	var lay: Array = []     # [sill or board mesh, half its thickness]
	var _tries: int = 0
	var _next_s: float = 0.0

	func _physics_process(delta: float) -> void:
		_next_s -= delta

		if _next_s > 0.0:
			return

		_next_s = 0.5
		_tries += 1

		if _tries > 40:
			set_physics_process(false)
			return

		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var inv: Transform3D = (get_parent() as Node3D).global_transform.affine_inverse()

		for row in posts:
			var post: MeshInstance3D = row[0]
			var top: float = float(row[1])
			var floor_y: float = _floor_under(space, inv, post, top - 0.05)

			if is_nan(floor_y) or floor_y >= top - 0.2:
				continue

			var length: float = top - floor_y + 0.1
			var box: BoxMesh = post.mesh as BoxMesh
			box.size = Vector3(box.size.x, length, box.size.z)
			post.position.y = top - length * 0.5

		for row in lay:
			var piece: MeshInstance3D = row[0]
			var floor_y: float = _floor_under(space, inv, piece, 1.2)

			if not is_nan(floor_y):
				piece.position.y = floor_y + float(row[1])

	# The ground's height (in the section's frame) straight under `piece`, from `from_y` down 2.5 m; NAN when the ray finds nothing.
	func _floor_under(space: PhysicsDirectSpaceState3D, inv: Transform3D, piece: MeshInstance3D, from_y: float) -> float:
		var section: Node3D = get_parent() as Node3D
		var start: Vector3 = section.global_transform * Vector3(piece.position.x, from_y, piece.position.z)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start, start - section.global_transform.basis.y.normalized() * 2.5, 1)
		query.hit_back_faces = false
		var skip: Array[RID] = []

		for attempt in 4:   # past a player, an animal or a built piece standing there: only the ground counts
			query.exclude = skip
			var hit: Dictionary = space.intersect_ray(query)

			if hit.is_empty():
				return NAN

			var thing: Object = hit.get("collider")

			if thing is CharacterBody3D or thing is RigidBody3D or (thing is Node and (thing as Node).has_meta("placed_structure")):
				skip.append(hit["rid"])
				continue

			return (inv * (hit["position"] as Vector3)).y

		return NAN

extends RefCounted

# How the Outrigged Canoe is drawn (docs/design/OutriggedCanoe.md sections 3, 4 and 9). Origin: the hull centre line at the waterline, the middle
# of the deck length; +Y up, the bow +Z, so +X is port: the float lies at x = +3.0. The Blender model (assets/models/structures/outrigged_canoe.glb,
# PR #2558) when it is in the project, else a plain built look. Nodes in the model: Hull, Float, Booms, Mast, Spars (SailFull, SailFurled under it),
# Paddle, Crate. Sail step 0 shows SailFurled; steps 1 to 3 show SailFull. The deck, hull and mast are solid. The whole canoe rides the swell (RaftBob).
# shortcut: SailFull shows at full size at every step above 0 (its open lower spar is in the same node); the spars do not turn to the wind.

const PieceLook := preload("res://src/client/piece_look.gd")
const RaftBob := preload("res://src/client/raft_bob.gd")
const MODEL := "res://assets/models/structures/outrigged_canoe.glb"
const HULL := Color(0.55, 0.3, 0.17)
const SAIL := Color(0.88, 0.8, 0.62)
const DECK_X := Vector2(-1.1, 1.5)     # deck edges across: starboard, port (section 9)
const FLOAT_AT := Vector3(3.0, 0.0, 0.7)

static var _hull_mat: StandardMaterial3D
static var _sail_mat: StandardMaterial3D


# c: the structure's "raft" row; state: the row's extra "raft" [sail step, anchor 1/0] from the server.
static func build(c: Dictionary, state: Array) -> Node3D:
	_make_materials()
	var root: Node3D = Node3D.new()
	root.name = "OutriggedCanoe"
	var hull: Node3D = RaftBob.new()
	hull.name = "Hull"
	root.add_child(hull)
	var step: int = int(state[0]) if state.size() > 0 else 0
	var deck_y: float = float(c.get("deck_y_m", 0.48))
	var length: float = float((c.get("deck_m", [2.6, 5.6]) as Array)[1])
	var mast_z: float = length * 0.5 - 0.4 * length

	# What you stand on and walk into, with the model or without: the deck, the hull below it and the mast.
	PieceLook._solid(hull, Vector3(DECK_X.y - DECK_X.x, 0.12, length), Vector3((DECK_X.x + DECK_X.y) * 0.5, deck_y - 0.06, 0.0))
	PieceLook._solid(hull, Vector3(1.2, 0.5, 9.0), Vector3(0.0, deck_y - 0.4, 0.0))
	PieceLook._solid(hull, Vector3(0.2, 2.0, 0.2), Vector3(0.0, deck_y + 1.0, mast_z))

	if ResourceLoader.exists(MODEL) and load(MODEL) is PackedScene:
		var model: Node3D = (load(MODEL) as PackedScene).instantiate() as Node3D
		hull.add_child(model)
		var full: Node3D = model.find_child("SailFull", true, false) as Node3D
		var furled: Node3D = model.find_child("SailFurled", true, false) as Node3D

		if full != null:
			full.visible = step > 0

		if furled != null:
			furled.visible = step <= 0

		return root

	# The plain look (no model file: Lane B and cloud clones): dugout hull, deck, float on 2 booms, mast, sail and paddle.
	var body: MeshInstance3D = PieceLook._cyl(hull, 0.6, 10.0, Vector3(0.0, deck_y - 0.55, 0.0), _hull_mat, 12)
	body.rotation.x = PI * 0.5

	for tip in [1.0, -1.0]:   # the upturned horns (image 3.1): stern higher than bow
		var horn: MeshInstance3D = PieceLook._cyl(hull, 0.25, 1.4 if tip > 0.0 else 2.0, Vector3(0.0, deck_y + (0.3 if tip > 0.0 else 0.6), tip * 5.0), _hull_mat, 8, 0.04)
		horn.rotation.x = -float(tip) * 0.6

	PieceLook._box(hull, Vector3(DECK_X.y - DECK_X.x, 0.08, length), Vector3((DECK_X.x + DECK_X.y) * 0.5, deck_y - 0.04, 0.0), PieceLook._planks)
	var ama: MeshInstance3D = PieceLook._cyl(hull, 0.19, 5.4, FLOAT_AT, _hull_mat, 10, 0.12)
	ama.rotation.x = PI * 0.5

	for z in [2.0, -0.6]:   # the 2 booms out to the float (image 3.3)
		var boom: MeshInstance3D = PieceLook._cyl(hull, 0.07, 2.8, Vector3(1.6, deck_y + 0.05, z), PieceLook._log, 8)
		boom.rotation.z = PI * 0.5

	PieceLook._cyl(hull, 0.09, 5.4, Vector3(0.0, deck_y + 2.7, mast_z), PieceLook._log, 8, 0.06)
	PieceLook._box(hull, Vector3(0.7, 0.6, 0.7), Vector3(0.0, deck_y + 0.3, -0.3), PieceLook._frame)   # the crate: F opens the canoe's store

	if step > 0:   # the crab-claw sail as one triangle between the spars (image 3.6), on the starboard side of the mast
		var sail: MeshInstance3D = MeshInstance3D.new()
		var tri: ArrayMesh = ArrayMesh.new()
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.2, deck_y + 0.6, length * 0.5), Vector3(-0.2, deck_y + 6.0, mast_z - 3.0), Vector3(-0.2, deck_y + 1.4, mast_z - 3.5)])
		tri.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		sail.mesh = tri
		sail.material_override = _sail_mat
		hull.add_child(sail)
	else:   # furled: rolled tight between the closed spars
		var roll: MeshInstance3D = PieceLook._cyl(hull, 0.15, 5.0, Vector3(-0.2, deck_y + 1.2, mast_z - 1.0), _sail_mat, 8)
		roll.rotation.x = PI * 0.5 - 0.25

	var paddle: MeshInstance3D = PieceLook._cyl(hull, 0.05, 2.4, Vector3(0.5, 0.9, -3.8), PieceLook._log, 6)   # the steering paddle at the stern
	paddle.rotation.x = 0.5
	PieceLook._box(hull, Vector3(0.05, 1.1, 0.45), Vector3(0.5, -0.2, -4.4), PieceLook._planks)
	return root


static func _make_materials() -> void:
	if _hull_mat != null:
		return

	PieceLook._materials()
	_hull_mat = StandardMaterial3D.new()
	_hull_mat.albedo_color = HULL
	_hull_mat.roughness = 0.9
	_sail_mat = StandardMaterial3D.new()
	_sail_mat.albedo_color = SAIL
	_sail_mat.roughness = 1.0
	_sail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # woven mat seen from both sides

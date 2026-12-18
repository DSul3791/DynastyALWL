extends RefCounted

# How the Log raft is drawn until its model is made (docs/design/LOG_RAFT.md sections 3, 4 and 9: the image's proportions at the smallest scale
# that fits 2 beds, a storage box and a campfire). Origin: the middle of the raft at the waterline; the bow is +Z. Seven 0.60 m hull logs half
# under the water, a plank deck on top (its top at deck_y_m), side rails and posts, the mast at 40% of the length from the bow with its yard, the
# square sail hanging from the yard by the sail step (none: rolled tight on the yard), the stern posts, rudder and tiller. The deck and mast are
# solid. The hull rocks gently on the water (RaftBob). Good enough placeholder; the Blender model replaces it.

const PieceLook := preload("res://src/client/piece_look.gd")
const RaftBob := preload("res://src/client/raft_bob.gd")
const SAIL := Color(0.86, 0.8, 0.66)
const PATCH := Color(0.66, 0.55, 0.38)
const ROPE := Color(0.62, 0.5, 0.32)

static var _sail_mat: StandardMaterial3D
static var _patch_mat: StandardMaterial3D
static var _rope_mat: StandardMaterial3D
const MODEL := "res://assets/models/structures/log_raft.glb"   # the Blender model when present (parts named below), else the built look


# What players stand on and bump into: the deck and the mast's foot. They rise and fall with the drawn hull on the swell but do not tilt
# (RaftBob tilt false): a player stands at the drawn deck's height and is not thrown about (at the rails the tilted deck may differ by about 0.2 m).
static func _solids(root: Node3D, c: Dictionary) -> void:
	var deck_y: float = float(c.get("deck_y_m", 0.36))
	var deck: Array = c.get("deck_m", [4.0, 5.6])
	var rise: Node3D = RaftBob.new()
	rise.name = "DeckRise"
	rise.tilt = false
	root.add_child(rise)
	PieceLook._solid(rise, Vector3(float(deck[0]), 0.12, float(deck[1])), Vector3(0.0, deck_y - 0.06, 0.0))
	PieceLook._solid(rise, Vector3(0.28, 2.0, 0.28), Vector3(0.0, deck_y + 1.0, float(deck[1]) * 0.5 - 0.4 * float(deck[1])))


# The model file: Y up, origin at the waterline middle, bow +Z. Parts: Hull, Mast, Yard, SailFull (origin on the yard line, hanging down -Y),
# SailFurled, Rudder, Tiller. Sail step 0 shows SailFurled; steps 1 to 3 show SailFull scaled down from the yard by the step. null: no file.
static func _from_model(state: Array) -> Node3D:
	if not ResourceLoader.exists(MODEL):
		return null

	var scene: Variant = load(MODEL)

	if not (scene is PackedScene):
		return null

	var root: Node3D = Node3D.new()
	root.name = "LogRaft"
	var bob: Node3D = RaftBob.new()
	bob.name = "Hull"
	root.add_child(bob)
	var model: Node3D = (scene as PackedScene).instantiate() as Node3D
	bob.add_child(model)
	var step: int = int(state[0]) if state.size() > 0 else 0
	var full: Node3D = model.find_child("SailFull", true, false) as Node3D
	var furled: Node3D = model.find_child("SailFurled", true, false) as Node3D

	if full != null:
		full.visible = step > 0
		full.scale.y = clampf(float(step) / 3.0, 0.05, 1.0)

	if furled != null:
		furled.visible = step <= 0

	return root


# c: the structure's "raft" row; state: the row's extra "raft" [sail step, anchor 1/0] from the server.
static func build(c: Dictionary, state: Array) -> Node3D:
	var model: Node3D = _from_model(state)

	if model != null:
		_solids(model, c)
		return model

	_make_materials()
	var root: Node3D = Node3D.new()
	root.name = "LogRaft"
	_solids(root, c)
	var hull: Node3D = RaftBob.new()
	hull.name = "Hull"
	root.add_child(hull)
	var deck_y: float = float(c.get("deck_y_m", 0.36))
	var deck: Array = c.get("deck_m", [4.0, 5.6])
	var width: float = float(deck[0])
	var length: float = float(deck[1])
	var hull_len: float = length + 0.2

	for k in 7:   # hull logs, ends a little staggered (image 3.1)
		var x: float = -1.8 + 0.6 * float(k)
		var r: float = 0.31 if k == 0 or k == 6 else 0.29
		var log_node: MeshInstance3D = PieceLook._cyl(hull, r, hull_len - 0.1 * float(k % 3), Vector3(x, deck_y - 0.08 - r, 0.05 * float((k * 2) % 3 - 1)), PieceLook._log, 10)
		log_node.rotation.x = PI * 0.5

	var planks: int = int(length / 0.25)

	for k in planks:   # deck planks laid across, small gaps (image 3.4)
		var z: float = -length * 0.5 + 0.125 + 0.25 * float(k)
		PieceLook._box(hull, Vector3(width, 0.06, 0.22), Vector3(0.0, deck_y - 0.03, z), PieceLook._planks)


	for side in [-1.0, 1.0]:   # side rails and posts with rope lashings (image 3.2, 3.3)
		var rail: MeshInstance3D = PieceLook._cyl(hull, 0.14, length, Vector3(side * (width * 0.5 - 0.1), deck_y + 0.08, 0.0), PieceLook._log, 8)
		rail.rotation.x = PI * 0.5

		for k in 5:
			var z: float = -length * 0.5 + 0.2 + 1.3 * float(k)
			PieceLook._box(hull, Vector3(0.2, 0.36, 0.2), Vector3(side * (width * 0.5 - 0.1), deck_y + 0.18, z), PieceLook._frame)
			var lash: MeshInstance3D = PieceLook._cyl(hull, 0.2, 0.12, Vector3(side * (width * 0.5 - 0.1), deck_y + 0.05, z + 0.2), _rope_mat, 10)
			lash.rotation.z = PI * 0.5

	var mast_z: float = length * 0.5 - 0.4 * length
	PieceLook._cyl(hull, 0.14, 5.15, Vector3(0.0, deck_y + 2.575, mast_z), PieceLook._log, 10, 0.09)   # mast (image 3.5)

	for h in [0.3, 1.0, 2.7, 4.8]:
		PieceLook._cyl(hull, 0.16, 0.14, Vector3(0.0, deck_y + h, mast_z), _rope_mat, 10)   # rope bands

	var yard_y: float = deck_y + 4.85
	var yard: MeshInstance3D = PieceLook._cyl(hull, 0.06, 4.75, Vector3(0.0, yard_y, mast_z + 0.18), PieceLook._log, 8)   # yard (image 3.6)
	yard.rotation.z = PI * 0.5
	var steps: int = maxi(int(c.get("sail_steps", 3)), 1)
	var share: float = clampf(float(state[0] if state.size() > 0 else 0) / float(steps), 0.0, 1.0)

	if share <= 0.0:   # furled: wrapped up tight on the yard (Dave 13 Dec 2026)
		var roll: MeshInstance3D = PieceLook._cyl(hull, 0.16, 4.1, Vector3(0.0, yard_y - 0.12, mast_z + 0.24), _sail_mat, 10)
		roll.rotation.z = PI * 0.5
	else:   # the sail drops one third of its height a step (LOG_RAFT.md A-10), the rest rolled on the yard
		var tall: float = 3.2 * share
		var sail: MeshInstance3D = MeshInstance3D.new()
		var quad: QuadMesh = QuadMesh.new()
		quad.size = Vector2(4.1, tall)
		sail.mesh = quad
		sail.material_override = _sail_mat
		sail.position = Vector3(0.0, yard_y - 0.08 - tall * 0.5, mast_z + 0.28)
		hull.add_child(sail)

		if share < 1.0:
			var rest: MeshInstance3D = PieceLook._cyl(hull, 0.11, 4.1, Vector3(0.0, yard_y - 0.1, mast_z + 0.24), _sail_mat, 10)
			rest.rotation.z = PI * 0.5

		if share >= 1.0:   # the two darker patches (image 3.7)
			PieceLook._box(hull, Vector3(0.63, 0.47, 0.01), Vector3(-1.5, yard_y - 2.8, mast_z + 0.29), _patch_mat)
			PieceLook._box(hull, Vector3(0.63, 0.47, 0.01), Vector3(1.3, yard_y - 1.7, mast_z + 0.29), _patch_mat)

	var stern_z: float = -length * 0.5
	for side in [-1.0, 1.0]:   # stern posts and cross beam (image 3.9)
		PieceLook._box(hull, Vector3(0.24, 1.6 + 0.3, 0.24), Vector3(side * 0.55, deck_y + 0.65, stern_z - 0.05), PieceLook._frame)

	PieceLook._box(hull, Vector3(1.4, 0.18, 0.18), Vector3(0.0, deck_y + 0.95, stern_z - 0.05), PieceLook._frame)
	PieceLook._box(hull, Vector3(0.08, 2.05, 0.8), Vector3(0.0, -0.225, stern_z - 0.55), PieceLook._planks)   # rudder blade, 1.25 m under water
	var tiller: MeshInstance3D = PieceLook._cyl(hull, 0.07, 2.4, Vector3(0.0, deck_y + 0.95, stern_z + 1.0), PieceLook._log, 8)   # tiller over the deck
	tiller.rotation.x = PI * 0.5
	var coil: MeshInstance3D = PieceLook._cyl(hull, 0.35, 0.1, Vector3(-1.2, deck_y + 0.05, length * 0.5 - 0.6), _rope_mat, 12)   # coiled rope at the bow
	coil.name = "RopeCoil"
	return root


static func _make_materials() -> void:
	if _sail_mat != null:
		return

	PieceLook._materials()
	_sail_mat = StandardMaterial3D.new()
	_sail_mat.albedo_color = SAIL
	_sail_mat.roughness = 1.0
	_sail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # cloth seen from both sides
	_patch_mat = StandardMaterial3D.new()
	_patch_mat.albedo_color = PATCH
	_patch_mat.roughness = 1.0
	_rope_mat = StandardMaterial3D.new()
	_rope_mat.albedo_color = ROPE
	_rope_mat.roughness = 1.0

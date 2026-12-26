extends RefCounted
# The approved Meshy models (hand-off MODELS_READY_FOR_GAME.md, 4 Dec 2026: stations, building sets, doors, storage, furniture, coops and cages, metal
# tools, weapons, camp items), drawn in place of the code-built looks wherever the model file is in the project. data/look/model_files.json maps a
# placed piece (structures.json kind) or a held item (looks.json id) to its .glb under assets/models; importing a group later is only the files.
# A missing file changes nothing: the code-built look is drawn exactly as before (Lane B and cloud clones have no models).
#
# Placed pieces keep everything the code-built look gives the game (its solids, fire and light hooks, the metas set on it): only its drawn meshes go,
# and the model is added in their place. Doors and gates swing the way the code-built ones do; lids and cage doors turn by set_open.

const PATH := "res://data/look/model_files.json"
const KEEP := ["Flames", "Coals", "Tongues", "Glow", "Embers", "ResourceSurface", "Load", "SawLog", "Base"]   # drawn hook nodes the game finds by name: kept with all under them (Load: the Log sleigh's logs, PieceLook.show_load; SawLog: the log a sawmill saws, MillMotion; Base: the sawmill's own foundation)
const MODEL_NODE := "GlbModel"
const LID_OPEN_DEG := -75.0     # a hinged chest lid: the hinge on the back top edge, the lid turned back about x (hand-off)
const LIFT_M := 0.3             # a crate, barrel, jar or basket lid lifted off
const GATE_OPEN_DEG := -90.0    # a gate leaf about its hinge, as PieceLook.gate swings it
const CAGE_OPEN_DEG := -100.0   # a cage door outward about its hinge (hand-off)
const MOVING := {"lid": "lid", "lift_lid": "lid", "gate": "leaf", "cage": "door"}   # kind -> the file's moving node (its name starts so: "leaf.001" imports as "leaf_001")

static var _data: Dictionary = {}
static var _kind_by_state: Dictionary = {}
static var _scenes: Dictionary = {}   # file -> its PackedScene, or null when it is not in the project (looked up once a run)
static var _held: Dictionary = {}     # item id -> the looks fields its model adds, {} when it has none here (looked up once a run)
static var _used: Dictionary = {}     # file -> true: asked for by scene() in this run (read_files: the next join's warm list)
static var _backing_meshes: Dictionary = {}   # a row's backing boxes and colour -> their one shared mesh
static var _loading: String = ""   # the one model file a loader thread reads now (files_ready)


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {"placed": {}, "held": {}}

	return _data


static func path_of(file: String) -> String:
	return file if file.begins_with("res://") else str(data().get("root", "res://assets/models/")) + file   # a full path: a model already in the game (the starter torch)


# The model file's scene, or null while it is not in the project. Held so the resource cache keeps it.
static func scene(file: String) -> PackedScene:
	_used[file] = true

	if not _scenes.has(file):
		var path: String = path_of(file)
		var status: int = ResourceLoader.load_threaded_get_status(path)

		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
			_scenes[file] = ResourceLoader.load_threaded_get(path) as PackedScene   # files_ready's loader thread: waits for it, never reads the file twice
		else:
			_scenes[file] = load(path) as PackedScene if ResourceLoader.exists(path) else null

	return _scenes[file]


# Every model file a placed row draws: its file, the one above it, its parts, a load's piece, a mill's saw and wheel (dress_as and its helpers).
static func files_of(row: Dictionary) -> Array:
	var out: Array = []

	for key in ["file", "load_file", "saw_file", "wheel_file"]:
		if row.has(key):
			out.append(str(row[key]))

	if (row.get("above", {}) as Dictionary).has("file"):
		out.append(str(row["above"]["file"]))

	for part in row.get("parts", []):
		if (part as Dictionary).has("file"):
			out.append(str(part["file"]))

	return out


# True when every model file of the piece drawn for `state` is read (or not in the project), so dress() reads nothing on the main thread.
# Else the files still to read are asked of a loader thread, one file at a time and only while `may_ask`; a later call is true. The caller
# passes DynastyBody.queue_open (the world's first draw done): many reads at once held a cold join (basic_look.gd, dynasty_body.gd).
# The first sight of a kind read its .glb on the main thread: Lane A #2780 Low run, "world items 112 ms for 1 added ... model 111 ms
# (slowest row: log_table)". Headless reads on the main thread as before (the dummy renderer's stores are not thread safe, dynasty_body.gd warm).
static func files_ready(state: int, may_ask: bool = true) -> bool:
	var row: Dictionary = placed_row(state)

	if row.is_empty() or DisplayServer.get_name() == "headless":
		return true

	var all_read: bool = true

	for file in files_of(row):
		if _scenes.has(file):
			continue

		var path: String = path_of(file)

		if not ResourceLoader.exists(path):
			_scenes[file] = null
			continue

		var status: int = ResourceLoader.load_threaded_get_status(path)

		if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			all_read = false

			if may_ask and (_loading == "" or ResourceLoader.load_threaded_get_status(_loading) != ResourceLoader.THREAD_LOAD_IN_PROGRESS):
				if ResourceLoader.load_threaded_request(path, "", false) == OK:   # no sub-threads (dynasty_body.gd: the join hang)
					_loading = path
				else:
					_scenes[file] = null   # never read: drawn with the code-built look, as a missing file
		elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			all_read = false
		elif status == ResourceLoader.THREAD_LOAD_LOADED:
			_scenes[file] = ResourceLoader.load_threaded_get(path) as PackedScene
		else:
			_scenes[file] = null   # THREAD_LOAD_FAILED: drawn with the code-built look, as a missing file

	return all_read


# The looks.json fields a held item's model adds (basic_look.gd entry merges them): the model path, its turn, length and grip, and the shape it is
# held as where its looks row is a placeholder. Empty while its file is not in the project.
# A "held" row (tools, weapons) wins; else an "items" row: the dropped and carried things (food, materials, plants, seeds, hand gear: Dave 5 Dec 2026
# "ok push all models"), drawn from their model wherever the item's look is drawn (lying loose, in the hand) and the built look otherwise.
static func held_look(item_id: String) -> Dictionary:
	if _held.has(item_id):
		return _held[item_id]

	var row: Dictionary = (data().get("held", {}) as Dictionary).get(item_id, (data().get("items", {}) as Dictionary).get(item_id, {}))
	var look: Dictionary = {}

	if not row.is_empty() and ResourceLoader.exists(path_of(str(row["file"]))):
		look = row.duplicate(true)
		look.erase("file")
		look["model"] = path_of(str(row["file"]))

	_held[item_id] = look
	return look


# An item drawn from an "items" row: its model is read when first drawn, or for the loose things every join sees on a loader thread at the join
# (BasicLook.warm_models), never all 700-odd files at once on a small graphics card (one tester has a GTX 1050).
static func is_item_model(item_id: String) -> bool:
	return not (data().get("held", {}) as Dictionary).has(item_id) and (data().get("items", {}) as Dictionary).has(item_id)


static func placed_row(state: int) -> Dictionary:
	if _kind_by_state.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
		var defs: Dictionary = parsed.get("structures", {}) if parsed is Dictionary else {}

		for kind in defs:
			var at: int = int(defs[kind].get("state", -1))

			if not _kind_by_state.has(at):   # the first kind with a state wins, as inventory_view._structure_by_state
				_kind_by_state[at] = str(kind)

	return (data().get("placed", {}) as Dictionary).get(_kind_by_state.get(state, ""), {})


# The piece's model drawn in place of its code-built meshes when the file is in the project; the node as it was otherwise.
static func dress(state: int, node: Node3D) -> Node3D:
	var row: Dictionary = placed_row(state)

	if row.is_empty() or node.get_node_or_null(MODEL_NODE) != null:   # a campfire's ghost is dressed already (dress_part)
		return node

	var packed: PackedScene = scene(str(row["file"]))
	return dress_as(node, row, packed) if packed != null else node


static func dress_as(node: Node3D, row: Dictionary, packed: PackedScene) -> Node3D:
	_strip(node)
	var kind: String = str(row.get("kind", "whole"))

	if kind == "door":
		# The code-built door's leaves (PieceLook.door_look: the root's plain Node3D children, origin on the hinge, already swung for the open look),
		# one copy on each; a double's second leaf is the first mirrored (hand-off: "the right leaf is the same file mirrored in X").
		var leaves: Array = node.get_children().filter(func(child: Node) -> bool: return child is Node3D and not (child is CollisionObject3D or child is MeshInstance3D))

		for i in leaves.size():
			var leaf: Node3D = _instance(packed, row)
			leaf.scale.x *= -1.0 if i == 1 else 1.0
			(leaves[i] as Node3D).add_child(leaf)

		return node

	node.add_child(_instance(packed, row))
	_dress_above(node, row)
	_dress_parts(node, row)
	_dress_load(node, row)
	_dress_mill(node, row)

	if bool(row.get("open", false)):
		set_open(node, true)

	return node


# A second model stacked on the first (a Window 2x4, Dave 18 Dec 2026: the window file 3.0 m tall at eye level, the tier's Wall 2x1 file over it):
# the row's "above" is a placed row of its own (file, at, scale_xyz, backing), drawn in the piece's space, not scaled with the first model.
static func _dress_above(node: Node3D, row: Dictionary) -> void:
	var above: Dictionary = row.get("above", {})
	var packed: PackedScene = scene(str(above["file"])) if above.has("file") else null

	if packed == null:
		return

	var top: Node3D = _instance(packed, above)
	top.name = "ModelAbove"
	node.add_child(top)


# More models beside the first (a Rustic - Barn doorway, Dave 20 Dec 2026: two log wall files cut narrow for the jambs and one over the opening):
# the row's "parts", each a placed row of its own (file, at, scale_xyz) drawn in the piece's space.
static func _dress_parts(node: Node3D, row: Dictionary) -> void:
	var n: int = 0

	for part in row.get("parts", []):
		var packed: PackedScene = scene(str(part["file"])) if (part as Dictionary).has("file") else null

		if packed != null:
			var model: Node3D = _instance(packed, part)
			model.name = "ModelPart%d" % n
			node.add_child(model)
			n += 1


# A loaded look's pieces (the Log sleigh's logs: the code-built Load1 to Load7) drawn from the row's "load_file" when that file is here too.
static func _dress_load(node: Node3D, row: Dictionary) -> void:
	var logs: Node = node.get_node_or_null("Load")
	var piece: PackedScene = scene(str(row["load_file"])) if row.has("load_file") else null

	if logs == null or piece == null:
		return

	for spot in logs.get_children():
		for child in spot.get_children():
			spot.remove_child(child)
			child.free()

		spot.add_child(piece.instantiate())


# A sawmill's other two models (kind "mill": the shed is the row's file): the frame saw on the shed floor ("saw_file" at "saw_at") and the water
# wheel under the code-built look's turning "Wheel" ("wheel_file"; its axle along the file's x turned onto the pivot's z, into the building).
static func _dress_mill(node: Node3D, row: Dictionary) -> void:
	var model: Node3D = node.get_node_or_null(MODEL_NODE) as Node3D
	var saw: PackedScene = scene(str(row["saw_file"])) if row.has("saw_file") else null
	var wheel: PackedScene = scene(str(row["wheel_file"])) if row.has("wheel_file") else null
	var pivot: Node3D = node.get_node_or_null("Wheel") as Node3D

	if model != null and saw != null:
		var frame: Node3D = saw.instantiate() as Node3D
		var at: Array = row.get("saw_at", [0.0, 0.0, 0.0])
		frame.position = Vector3(float(at[0]), float(at[1]), float(at[2]))
		model.add_child(frame)

	if pivot != null and wheel != null:
		var turning: Node3D = wheel.instantiate() as Node3D
		turning.rotation.y = PI * 0.5
		pivot.add_child(turning)


# The first node under `model` whose name starts with `prefix` (a model's moving part), or null.
static func find_part(model: Node, prefix: String) -> Node3D:
	return _part(model, prefix)


# One named part of a code-built look swapped for the piece's model (the campfire: its stone ring "FireBase" goes, the flames, coals, smoke and
# light stay), the model scaled by `scale` (the fire's size).
static func dress_part(node: Node3D, kind: String, part: String, scale: float = 1.0) -> Node3D:
	var row: Dictionary = (data().get("placed", {}) as Dictionary).get(kind, {})
	var packed: PackedScene = scene(str(row["file"])) if not row.is_empty() else null
	var old: Node = node.get_node_or_null(part)

	if packed == null or old == null:
		return node

	node.remove_child(old)
	old.free()
	var model: Node3D = _instance(packed, row)
	model.scale *= scale
	node.add_child(model)
	return node


# How far a lit fixture's flames and light move on a piece drawn from its model (the row's "fixture_shift": the model's flame spot less the code-built
# one, BuildingLook.lit_fixture). Zero on a code-built piece.
static func fixture_shift(state: int, node: Node3D) -> Vector3:
	var shift: Array = placed_row(state).get("fixture_shift", [])

	if shift.size() != 3 or node.get_node_or_null(MODEL_NODE) == null:
		return Vector3.ZERO

	return Vector3(float(shift[0]), float(shift[1]), float(shift[2]))


# A held item's model as its own node, turned by the row's "hold_turn_deg" about y and placed by "hold_at" (the shields: the face toward the hand's
# -z, the grip bar on the hand). Null while the file is not in the project.
static func held_node(item_id: String) -> Node3D:
	var row: Dictionary = (data().get("held", {}) as Dictionary).get(item_id, {})
	var packed: PackedScene = scene(str(row["file"])) if not row.is_empty() else null

	if packed == null:
		return null

	var model: Node3D = packed.instantiate() as Node3D
	var at: Array = row.get("hold_at", [0.0, 0.0, 0.0])
	model.rotation.y = deg_to_rad(float(row.get("hold_turn_deg", 0.0)))
	model.position = Vector3(float(at[0]), float(at[1]), float(at[2]))
	return model


# Opens or shuts the moving part of a dressed piece (a chest lid, a crate lid lifted off, a gate leaf, a cage door). False when it has none
# (no model file, a door, a whole piece).
static func set_open(node: Node3D, open: bool) -> bool:
	var model: Node3D = node.get_node_or_null(MODEL_NODE) as Node3D

	if model == null:
		return false

	var kind: String = str(model.get_meta("kind", "whole"))
	var part: Node3D = _part(model, str(MOVING.get(kind, "")))

	if part == null:
		return false

	if not part.has_meta("rest"):
		part.set_meta("rest", part.transform)

	var rest: Transform3D = part.get_meta("rest")
	part.transform = rest

	if open:
		match kind:
			"lid":
				part.rotate_object_local(Vector3.RIGHT, deg_to_rad(LID_OPEN_DEG))
			"lift_lid":
				part.position.y += LIFT_M
			"gate":
				part.rotate_object_local(Vector3.UP, deg_to_rad(GATE_OPEN_DEG))
			"cage":
				part.rotate_object_local(Vector3.UP, deg_to_rad(CAGE_OPEN_DEG))

	return true


static func _instance(packed: PackedScene, row: Dictionary) -> Node3D:
	var model: Node3D = packed.instantiate() as Node3D
	model.name = MODEL_NODE
	model.set_meta("kind", str(row.get("kind", "whole")))
	model.scale = Vector3.ONE * float(row.get("scale", 1.0))

	if row.get("scale_xyz", []).size() == 3:   # a chicken coop's tier: its floor by its birds, its height a little (R-ANIMAL-COOP-TIERS)
		model.scale = Vector3(float(row["scale_xyz"][0]), float(row["scale_xyz"][1]), float(row["scale_xyz"][2]))
	var at: Array = row.get("at", [0.0, 0.0, 0.0])
	model.position = Vector3(float(at[0]), float(at[1]), float(at[2]))

	if not (row.get("backing", []) as Array).is_empty():
		var backing: MeshInstance3D = MeshInstance3D.new()
		backing.name = "Backing"
		backing.mesh = _backing_mesh(row["backing"], str(row.get("backing_color", "#3b2a1c")))
		model.add_child(backing)

	return model


# Plain boxes under a model with slits in it (the wooden ceiling: thin gaps between its boards and an open space under them over a wall top let
# daylight into a closed room, test_build_holds 5 Dec 2026), each [size x, y, z, centre x, y, z] in the file's own metres. Hidden inside the boards or
# along the piece's edges like a rim joist, so the approved look stays as it is. One mesh for all the boxes, built once and shared by every piece
# (one node and one draw per piece).
static func _backing_mesh(boxes: Array, color: String) -> ArrayMesh:
	var key: String = color + str(boxes)

	if not _backing_meshes.has(key):
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = Color.html(color)
		material.roughness = 1.0
		var maker: SurfaceTool = SurfaceTool.new()
		maker.begin(Mesh.PRIMITIVE_TRIANGLES)

		for box in boxes:
			var shape: BoxMesh = BoxMesh.new()
			shape.size = Vector3(float(box[0]), float(box[1]), float(box[2]))
			maker.append_from(shape, 0, Transform3D(Basis.IDENTITY, Vector3(float(box[3]), float(box[4]), float(box[5]))))

		maker.set_material(material)
		_backing_meshes[key] = maker.commit()

	return _backing_meshes[key]


static func _part(model: Node, prefix: String) -> Node3D:
	if prefix == "":
		return null

	for child in model.find_children("*", "Node3D", true, false):
		if str(child.name).begins_with(prefix):
			return child as Node3D

	return null


# Takes out the code-built look's drawn meshes, keeping its solids, lights, particles and named hook nodes.
static func _strip(node: Node) -> void:
	for child in node.get_children():
		if str(child.name) in KEEP:
			continue

		_strip(child)

		if child is MeshInstance3D:
			if child.get_child_count() == 0:
				node.remove_child(child)
				child.free()
			else:
				(child as MeshInstance3D).mesh = null


# The feature warm (feature_warm.gd) reads the last join's model files on a loader thread while the client waits behind the Joining window, and
# hands each one here: a row near the spawn then finds its file read (#2791, Lane A 22 Dec 2026: a first-draw frame of 1106 ms, "inventory:
# world items 1073", first shown log_bench). A file already looked up keeps what it has.
static func remember(file: String, packed: PackedScene) -> void:
	if not _scenes.has(file):
		_scenes[file] = packed


static func has_scene(file: String) -> bool:
	return _scenes.has(file)


# The model files drawn from in this run (scene() asked for them and they are in the project), for the next join's warm; a file the warm
# read that nothing asked for is not listed, so the list ages out.
static func read_files() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()

	for file in _used:
		if _scenes.get(file) != null:
			out.append(str(file))

	return out

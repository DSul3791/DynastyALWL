extends Node3D

# The trainers' caravan wagons round Edda and Hob's camp (Dave 5 Dec 2026: "lets pretend they are all in the same Caravan with Hobb and Edda. So
# you need to Make a wagon of some sort for each one"). data/npcs/camp.json "caravan". Scenery drawn by the client only, like Hob's wagon
# (hob_wagon.gd): within draw_m each is built, set on its wheels' ground and given one solid box; past it, freed. Its Meshy model (the row's "model",
# loaded on a worker, turned model_turn_deg) is drawn when the file is there; without it (a clone without the model files) a stand-in of plain shapes:
# a plank box on four wheels with its roof (canvas hoops, plank roof, tarp, a small cabin or an awning), its colours and size from the row.
# Its draught animals (draft, draft_n) stand unhitched past the tongue, the game's own horse and cow models (animal_maker, animal_view.gd
# standing_model), their idle playing only within animate_m. The grass within clear_m is left out (clear_spots, terrain_client _sync_cleared); trees and
# shrubs by flora_placer.gd; nothing is put down within keep_m (npc_camp.gd).
# shortcut: the draught animals are scenery standing in place (no walking, no server animal); no Low copy of the wagon models yet.

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const BuildingLook := preload("res://src/client/building_look.gd")
const MARKERS_PATH := "res://data/npcs/markers.json"
const WHEEL_R := 0.5

var ground_below: Callable   # (Vector3) -> ground height under the point, NAN where the ground's collision is not there yet
var animal_maker: Callable   # (kind: String, id: int) -> Node3D or null while its files load (animal_view.gd standing_model)

var _built: Dictionary = {}   # wagon id -> its Node3D
var _paints: Dictionary = {}   # colour -> its material, shared by every wagon
var _animals: Dictionary = {}   # wagon id -> its draught animals still to stand (count), or the AnimationPlayers of those standing
var _asked: Dictionary = {}   # model path -> true once its worker load was asked
var _scenes: Dictionary = {}   # model path -> its PackedScene, or null when it failed, once its load is done
var _players: Dictionary = {}   # wagon id -> the idle players of the animals stood so far
static var _lengths: Dictionary = {}   # animal kind -> its models.json length_m
static var _spots: Array = []
var _chairs: Node3D = null   # the camp's fixed chairs (R-NPC-CAMP-WAGONS), built once near
static var _chair_spots: Array = []   # [x, z, heading] of each


static func cfg() -> Dictionary:
	return NpcCamp.cfg().get("caravan", {})


# Spots for the grass clearing (placed_clearing.json radius_m 3 round each): the wagon's middle and a ring at clear_m - 2.
static func clear_spots() -> Array:
	if not _spots.is_empty():
		return _spots

	var ring_m: float = maxf(float(cfg().get("clear_m", 5.0)) - 2.0, 0.0)

	for w in NpcCamp.all_wagons():   # the far vendors' carts too (G12)
		var at: Vector2 = Vector2(float(w["x"]), float(w["z"]))
		_spots.append(Vector3(at.x, 0.0, at.y))

		for k in 6:
			var p: Vector2 = at + Vector2.from_angle(TAU * float(k) / 6.0) * ring_m
			_spots.append(Vector3(snappedf(p.x, 0.01), 0.0, snappedf(p.y, 0.01)))

	return _spots


# Ten times a second: each wagon built within draw_m of the player, freed past it (with slack so the edge does not flicker); its animals
# stood once their models are loaded, and their idle played only near.
func update(player: Vector3) -> void:
	var draw_m: float = float(cfg().get("draw_m", 200.0))
	var animate_m: float = float(cfg().get("animate_m", 60.0))

	_update_chairs(player, draw_m)

	for w in NpcCamp.all_wagons():   # the far vendors' carts too (G12)
		var id: String = str(w["id"])
		var d: float = Vector2(player.x, player.z).distance_to(Vector2(float(w["x"]), float(w["z"])))

		if _built.has(id):
			if d > draw_m + 30.0:
				(_built[id] as Node3D).queue_free()
				_built.erase(id)
				_animals.erase(id)
				_players.erase(id)
			else:
				_stand_animals(w, _built[id], d <= animate_m)
		elif d <= draw_m:
			var scene: Variant = _model_scene(str(w.get("model", "")))

			if scene == null:
				continue   # its model is still loading

			var node: Node3D = _place(w, scene if scene is PackedScene else null)

			if node != null:
				add_child(node)
				_built[id] = node
				_animals[id] = int(w.get("draft_n", 0))


# The camp's chairs stay where they are (Dave 11 Dec 2026, R-NPC-CAMP-WAGONS: "their chairs should be permanently set by the fires under their
# tree"): one by each fire for each of its sitters (NpcCamp.seats, where the server sits them) and one on every chair and table marker
# (markers.json), turned as the NPC sits on it (npc_view.gd: node yaw -heading - PI/2). Built once within draw_m of the camp tree, freed past it.
func _update_chairs(player: Vector3, draw_m: float) -> void:
	var tree: Vector2 = NpcCamp.tree_spot()

	if not tree.is_finite():
		return

	var d: float = Vector2(player.x, player.z).distance_to(tree)

	if _chairs != null:
		if d > draw_m + 30.0:
			_chairs.queue_free()
			_chairs = null

		return

	if d > draw_m or not ground_below.is_valid():
		return

	if _chair_spots.is_empty():   # read once: the fire seats and the shipped chair and table markers (an admin-added marker gets none: server only)
		for seat in NpcCamp.seats():
			_chair_spots.append([float(seat["x"]), float(seat["z"]), float(seat["heading"])])

		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MARKERS_PATH)) if FileAccess.file_exists(MARKERS_PATH) else null

		for row in (parsed.get("markers", []) if parsed is Dictionary else []):
			if str(row.get("kind", "")) in ["chair", "table"]:
				_chair_spots.append([float(row["x"]), float(row["z"]), deg_to_rad(float(row.get("yaw", 0.0)))])

	var ys: Array = []

	for spot in _chair_spots:
		var y: float = float(ground_below.call(Vector3(spot[0], 0.0, spot[1])))

		if is_nan(y):
			return   # its ground is not in yet: the next update tries again

		ys.append(y)

	var root: Node3D = Node3D.new()
	root.name = "CampChairs"

	for k in _chair_spots.size():
		var spot: Array = _chair_spots[k]
		var chair: Node3D = BuildingLook.chair()
		chair.position = Vector3(spot[0], ys[k], spot[1])
		chair.rotation.y = -float(spot[2]) - PI * 0.5
		root.add_child(chair)

	add_child(root)
	_chairs = root


# The wagon's model once its worker load is done: the PackedScene, false with no file (the stand-in is drawn), null while it loads.
func _model_scene(path: String) -> Variant:
	if path == "" or DisplayServer.get_name() == "headless" or not ResourceLoader.exists(path):
		return false   # headless runs draw the stand-in: the dummy renderer's stores are not thread safe (hob_wagon.gd)

	if _scenes.has(path):
		return _scenes[path] if _scenes[path] != null else false   # tried and failed: the stand-in, never loaded again

	if not _asked.has(path):
		_asked[path] = true

		if ResourceLoader.load_threaded_request(path) != OK:
			return false

	var status: int = ResourceLoader.load_threaded_get_status(path)

	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return null

	var got: Resource = ResourceLoader.load_threaded_get(path) if status == ResourceLoader.THREAD_LOAD_LOADED else null
	_scenes[path] = got as PackedScene   # null when it failed
	return _scenes[path] if _scenes[path] != null else false


# The draught animals stand past the tongue, facing on (+x), side by side; one at a time as its model is ready. `near`: their idle plays, else holds.
func _stand_animals(w: Dictionary, root: Node3D, near: bool) -> void:
	var id: String = str(w["id"])
	var state: Variant = _animals.get(id, 0)

	if state is Array:
		for player in state:
			if is_instance_valid(player) and (player as AnimationPlayer).is_playing() != near:
				if near:
					(player as AnimationPlayer).play()
				else:
					(player as AnimationPlayer).pause()

		return

	if int(state) <= 0:
		_animals[id] = []
		return

	if not animal_maker.is_valid():
		return   # not wired yet: the next update asks again

	var row: Dictionary = cfg().get("draught", {}).get(str(w.get("draft", "")), {})
	var n: int = int(w.get("draft_n", 0))
	var k: int = n - int(state)
	var animal: Node3D = animal_maker.call(str(row.get("kind", "")), id.hash() % 997 + k) if not row.is_empty() else null

	if animal == null:
		if row.is_empty():
			_animals[id] = []

		return   # its files still load: the next update asks again

	var length: float = float(w.get("size", [4.0])[0])
	var want_m: float = float(row.get("length_m", 2.4))
	var holder: Node3D = Node3D.new()   # the animal's own spot: the model keeps the scale and turn the animal view gave it
	holder.name = "Draught%d" % k
	holder.position = Vector3(length * 0.5 + want_m * 0.5 + 0.3, 0.0, 0.0 if n == 1 else (float(k) - 0.5 * float(n - 1)) * 1.5)
	holder.rotation.y = -PI * 0.5   # its front (-z) turned to the wagon's front (+x)
	holder.scale = Vector3.ONE * (want_m / _species_length(str(row.get("kind", ""))))
	holder.add_child(animal)
	root.add_child(holder)

	if w.has("draft_tint"):
		_tint(animal, _colour(w["draft_tint"]))

	var players: Array = _players.get(id, [])

	if animal.has_meta("player") and (animal.get_meta("player") as AnimationPlayer).is_playing():
		players.append(animal.get_meta("player"))   # only a player with its idle started: play() resumes it

	_players[id] = players
	_animals[id] = int(state) - 1

	if int(_animals[id]) <= 0:
		_animals[id] = _players[id]
		_players.erase(id)


# The length the animal view draws a species at (data/animals/models.json length_m), so a pony is the horse made smaller.
static func _species_length(kind: String) -> float:
	if not _lengths.has(kind):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/models.json"))
		var row: Dictionary = (parsed as Dictionary).get("species", {}).get(kind, {}) if parsed is Dictionary else {}
		_lengths[kind] = maxf(float(row.get("length_m", 2.4)), 0.1)

	return float(_lengths[kind])


# Every surface of the model painted over with `tint` (Durgrim's black oxen): its own colour texture kept, multiplied by the tint.
static func _tint(model: Node3D, tint: Color) -> void:
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var inst: MeshInstance3D = mesh as MeshInstance3D

		for k in inst.get_surface_override_material_count():
			var was: Material = inst.get_active_material(k)

			if was is BaseMaterial3D:
				var dark: BaseMaterial3D = (was as BaseMaterial3D).duplicate() as BaseMaterial3D
				dark.albedo_color = dark.albedo_color * tint
				inst.set_surface_override_material(k, dark)


# The wagon set down once the ground under its four wheels is there (null while it waits): level on their mean height, tilted to their slope.
func _place(w: Dictionary, scene: PackedScene) -> Node3D:
	if not ground_below.is_valid():
		return null

	var size: Array = w.get("size", [4.0, 1.8, 2.2])
	var length: float = float(size[0])
	var width: float = float(size[1])
	var height: float = float(size[2])
	var yaw: float = deg_to_rad(float(w.get("yaw", 0.0)))
	var turn: Basis = Basis(Vector3.UP, yaw)
	var at: Vector3 = Vector3(float(w["x"]), 0.0, float(w["z"]))
	var heights: Array = []

	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var off: Vector3 = turn * Vector3(corner.x * length * 0.35, 0.0, corner.y * width * 0.5)
		var h: float = float(ground_below.call(at + off))

		if is_nan(h):
			return null   # its ground is not in yet: the next update tries again

		heights.append(h)

	var pitch: float = atan2(((heights[1] + heights[3]) - (heights[0] + heights[2])) * 0.5, length * 0.7)
	var roll: float = atan2(((heights[2] + heights[3]) - (heights[0] + heights[1])) * 0.5, width)
	var root: Node3D = Node3D.new()
	root.name = "Caravan_" + str(w["id"])
	root.position = Vector3(at.x, (heights[0] + heights[1] + heights[2] + heights[3]) * 0.25, at.z)
	root.basis = turn * Basis(Vector3.FORWARD, -pitch) * Basis(Vector3.RIGHT, -roll)
	if scene != null:
		var model: Node3D = scene.instantiate() as Node3D
		model.rotation.y = deg_to_rad(float(cfg().get("model_turn_deg", 180.0)))   # the model's front (-x) to the stand-in's (+x)
		root.add_child(model)
		_solid(root, length, width, height)
		return root

	var wood: Color = _colour(w.get("body", [0.4, 0.28, 0.16]))
	var cover: Color = _colour(w.get("roof", [0.8, 0.76, 0.6]))
	var bed_y: float = WHEEL_R * 1.5
	var box_h: float = minf(0.7, height - bed_y)
	_box(root, Vector3(length, 0.12, width), Vector3(0.0, bed_y, 0.0), wood)   # the floor
	_box(root, Vector3(length, box_h, 0.06), Vector3(0.0, bed_y + box_h * 0.5, width * 0.5), wood)   # the sides
	_box(root, Vector3(length, box_h, 0.06), Vector3(0.0, bed_y + box_h * 0.5, -width * 0.5), wood)
	_box(root, Vector3(0.06, box_h, width), Vector3(length * 0.5, bed_y + box_h * 0.5, 0.0), wood)
	_box(root, Vector3(0.06, box_h, width), Vector3(-length * 0.5, bed_y + box_h * 0.5, 0.0), wood)
	_box(root, Vector3(1.6, 0.08, 0.08), Vector3(length * 0.5 + 0.8, WHEEL_R * 0.6, 0.35), wood)   # the shafts, resting low at the front (+x)
	_box(root, Vector3(1.6, 0.08, 0.08), Vector3(length * 0.5 + 0.8, WHEEL_R * 0.6, -0.35), wood)
	var top: float = bed_y + box_h
	var roof_h: float = maxf(height - top, 0.1)

	match str(w.get("roof_kind", "")):
		"hoops":   # a canvas top on hoops
			var canvas: CylinderMesh = CylinderMesh.new()
			canvas.top_radius = width * 0.5
			canvas.bottom_radius = width * 0.5
			canvas.height = length * 0.9
			_mesh(root, canvas, Vector3(0.0, top, 0.0), Vector3(0.0, 0.0, PI * 0.5), cover, Vector3(roof_h / (width * 0.5), 1.0, 1.0))   # its local x is up once turned: squashed to the roof height, the lower half inside the box
		"planks", "cabin":   # a boarded house on the bed (the cabin only over its front part)
			var long: float = length if str(w.get("roof_kind", "")) == "planks" else length * 0.35
			var mid_x: float = 0.0 if str(w.get("roof_kind", "")) == "planks" else length * 0.5 - long * 0.5
			_box(root, Vector3(long, roof_h * 0.8, width), Vector3(mid_x, top + roof_h * 0.4, 0.0), wood.darkened(0.15))
			_box(root, Vector3(long + 0.2, roof_h * 0.2, width + 0.2), Vector3(mid_x, top + roof_h * 0.9, 0.0), cover)

			if str(w.get("roof_kind", "")) == "cabin":
				for k in 3:   # a few trimmed logs on the open bed behind it
					var log_mesh: CylinderMesh = CylinderMesh.new()
					log_mesh.top_radius = 0.22
					log_mesh.bottom_radius = 0.22
					log_mesh.height = length * 0.6
					_mesh(root, log_mesh, Vector3(-length * 0.18, bed_y + 0.3, (float(k) - 1.0) * 0.48), Vector3(0.0, 0.0, PI * 0.5), wood.lightened(0.15), Vector3.ONE)
		"tarp":   # a low tarp over the load
			_box(root, Vector3(length * 0.55, roof_h * 0.6, width * 0.95), Vector3(-length * 0.2, top + roof_h * 0.3, 0.0), cover)
		"awning":   # a striped cloth on four poles
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				_box(root, Vector3(0.05, roof_h, 0.05), Vector3(corner.x * length * 0.45, top + roof_h * 0.5, corner.y * width * 0.45), wood)

			_box(root, Vector3(length * 0.95, 0.05, width * 0.95), Vector3(0.0, top + roof_h, 0.0), cover)

	if bool(w.get("chimney", false)):
		var pipe: CylinderMesh = CylinderMesh.new()
		pipe.top_radius = 0.1
		pipe.bottom_radius = 0.1
		pipe.height = 0.8
		_mesh(root, pipe, Vector3(-length * 0.25, height + 0.3, width * 0.2), Vector3.ZERO, Color(0.25, 0.25, 0.27), Vector3.ONE)

	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var wheel: CylinderMesh = CylinderMesh.new()
		wheel.top_radius = WHEEL_R
		wheel.bottom_radius = WHEEL_R
		wheel.height = 0.1
		wheel.radial_segments = 14
		_mesh(root, wheel, Vector3(corner.x * length * 0.35, WHEEL_R, corner.y * (width * 0.5 + 0.08)), Vector3(PI * 0.5, 0.0, 0.0), wood.darkened(0.35), Vector3.ONE)

	_solid(root, length, width, height)
	return root


# One solid box over the wagon, its length along x.
static func _solid(root: Node3D, length: float, width: float, height: float) -> void:
	var solid: StaticBody3D = StaticBody3D.new()
	solid.set_meta("placed_structure", true)   # not rock: the cave module's enclosure rays skip it (BUG-027)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(length, height, width + 0.2)
	shape.shape = box
	shape.position = Vector3(0.0, height * 0.5, 0.0)
	solid.add_child(shape)
	root.add_child(solid)


static func _colour(rgb: Array) -> Color:
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))


func _box(parent: Node3D, size: Vector3, at: Vector3, colour: Color) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	_mesh(parent, mesh, at, Vector3.ZERO, colour, Vector3.ONE)


func _mesh(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, turn: Vector3, colour: Color, stretch: Vector3) -> void:
	var paint: StandardMaterial3D = _paints.get(colour)

	if paint == null:   # one material per colour for all the wagons, so a camp of stand-ins costs few materials
		paint = StandardMaterial3D.new()
		paint.albedo_color = colour
		paint.roughness = 0.9
		_paints[colour] = paint

	mesh.material = paint
	var piece: MeshInstance3D = MeshInstance3D.new()
	piece.mesh = mesh
	piece.position = at
	piece.rotation = turn
	piece.scale = stretch
	parent.add_child(piece)

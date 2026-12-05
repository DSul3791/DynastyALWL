extends Node3D

# The trainers' caravan wagons round Edda and Hob's camp (Dave 5 Dec 2026: "lets pretend they are all in the same Caravan with Hobb and Edda. So
# you need to Make a wagon of some sort for each one"). data/npcs/camp.json "caravan". Scenery drawn by the client only, like Hob's wagon
# (hob_wagon.gd): within draw_m each is built, set on its wheels' ground and given one solid box; past it, freed. Until its Meshy model is wired
# (the row's "model") each is a stand-in of plain shapes: a plank box on four wheels with its roof (canvas hoops, plank roof, tarp, a small cabin
# or an awning), its colours and size from the row. The grass within clear_m is left out (clear_spots, terrain_client _sync_cleared); trees and
# shrubs by flora_placer.gd; nothing is put down within keep_m (npc_camp.gd).
# shortcut: stand-in shapes and no draught animals until the wagon models arrive (thread "Use the new models in game" wires "model").

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const WHEEL_R := 0.5

var ground_below: Callable   # (Vector3) -> ground height under the point, NAN where the ground's collision is not there yet

var _built: Dictionary = {}   # wagon id -> its Node3D
var _paints: Dictionary = {}   # colour -> its material, shared by every wagon
static var _spots: Array = []


static func cfg() -> Dictionary:
	return NpcCamp.cfg().get("caravan", {})


# Spots for the grass clearing (placed_clearing.json radius_m 3 round each): the wagon's middle and a ring at clear_m - 2.
static func clear_spots() -> Array:
	if not _spots.is_empty():
		return _spots

	var ring_m: float = maxf(float(cfg().get("clear_m", 5.0)) - 2.0, 0.0)

	for w in NpcCamp.caravan_wagons():
		var at: Vector2 = Vector2(float(w["x"]), float(w["z"]))
		_spots.append(Vector3(at.x, 0.0, at.y))

		for k in 6:
			var p: Vector2 = at + Vector2.from_angle(TAU * float(k) / 6.0) * ring_m
			_spots.append(Vector3(snappedf(p.x, 0.01), 0.0, snappedf(p.y, 0.01)))

	return _spots


# Ten times a second: each wagon built within draw_m of the player, freed past it (with slack so the edge does not flicker).
func update(player: Vector3) -> void:
	var draw_m: float = float(cfg().get("draw_m", 200.0))

	for w in NpcCamp.caravan_wagons():
		var id: String = str(w["id"])
		var d: float = Vector2(player.x, player.z).distance_to(Vector2(float(w["x"]), float(w["z"])))

		if _built.has(id):
			if d > draw_m + 30.0:
				(_built[id] as Node3D).queue_free()
				_built.erase(id)
		elif d <= draw_m:
			var node: Node3D = _place(w)

			if node != null:
				add_child(node)
				_built[id] = node


# The wagon set down once the ground under its four wheels is there (null while it waits): level on their mean height, tilted to their slope.
func _place(w: Dictionary) -> Node3D:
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

	var solid: StaticBody3D = StaticBody3D.new()
	solid.set_meta("placed_structure", true)   # not rock: the cave module's enclosure rays skip it (BUG-027)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(length, height, width + 0.2)
	shape.shape = box
	shape.position = Vector3(0.0, height * 0.5, 0.0)
	solid.add_child(shape)
	root.add_child(solid)
	return root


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

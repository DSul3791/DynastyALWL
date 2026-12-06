extends RefCounted

# How a bridge is drawn (Dave 5 Dec 2026, R-BUILD-BRIDGES; docs/design/BRIDGES.md; the shape in src/shared/bridge_rules.gd). Origin: the middle
# of the deck at its top; the deck runs along Z, the near ramp off +Z and the far ramp off -Z, each falling 1 in `slope` for its own length (ra, rb
# from the server, so every player draws the same bridge), and its supports (sup: each one's height from the deck's underside, at
# BridgeRules.support_spots). By the structure's tier: Crude (the plan's Basic row) round logs lashed with twine; Rustic (Log row) squared cedar timbers
# pinned, on log cribs; Refined (Fine wood row) smooth boards between rails, on trestles; Sturdy (Mason row) cut grey stone with low parapets, on
# stone piers. Deck, ramps and supports are solid, so you walk up one ramp, over and down the other. Good enough placeholders; no Meshy model.

const BridgeRules := preload("res://src/shared/bridge_rules.gd")
const PieceLook := preload("res://src/client/piece_look.gd")
const LOG_SIDES := 8          # a round log's sides: enough to read round at walking distance, few triangles
const ROPE := Color(0.55, 0.45, 0.3)

static var _log_mat: StandardMaterial3D
static var _rope_mat: StandardMaterial3D


static func build(c: Dictionary, ra: float, rb: float, sup: Array = []) -> Node3D:
	_make_materials()
	var root: Node3D = Node3D.new()
	root.name = "Bridge"
	var tier: String = str(c.get("tier", "crude"))
	var length: float = BridgeRules.deck_m(c)
	var width: float = float(c.get("width_m", 2.0))
	var thick: float = float(c.get("thick_m", 0.3))
	_span(root, tier, length, width, thick, 0.0)
	var fall: float = atan(1.0 / float(c.get("slope", 6.0)))

	for end in [[ra, 1.0], [rb, -1.0]]:
		if float(end[0]) <= 0.0:
			continue

		var ramp: Node3D = Node3D.new()
		ramp.position = Vector3(0.0, 0.0, float(end[1]) * length * 0.5)
		ramp.rotation.x = fall * float(end[1])   # +Z falls for the near ramp, -Z for the far one
		root.add_child(ramp)
		_span(ramp, tier, float(end[0]), width, thick, float(end[0]) * 0.5 * float(end[1]))

	var spots: Array = BridgeRules.support_spots(c)

	for k in mini(spots.size(), sup.size()):
		_support(root, tier, float(sup[k]), width, thick, length * 0.5 - float(spots[k]))   # spots run from the near end, at +Z

	return root


# One run of deck `length` long across `width`, its top at y 0, centred at z `mid`, with one solid slab to walk on.
static func _span(parent: Node3D, tier: String, length: float, width: float, thick: float, mid: float) -> void:
	match tier:
		"refined":
			PieceLook._box(parent, Vector3(width, 0.08, length), Vector3(0.0, -0.04, mid), PieceLook._fine)   # smooth boards laid across
			PieceLook._box(parent, Vector3(0.16, thick - 0.08, length), Vector3(-width * 0.5 + 0.08, -thick * 0.5 - 0.04, mid), PieceLook._frame)
			PieceLook._box(parent, Vector3(0.16, thick - 0.08, length), Vector3(width * 0.5 - 0.08, -thick * 0.5 - 0.04, mid), PieceLook._frame)

			for side in [-1.0, 1.0]:
				var x: float = side * (width * 0.5 - 0.05)
				PieceLook._box(parent, Vector3(0.08, 0.08, length), Vector3(x, 0.95, mid), PieceLook._fine)   # hand rail
				var posts: int = maxi(int(ceil(length / 2.0)), 1)

				for k in posts + 1:
					PieceLook._box(parent, Vector3(0.1, 1.0, 0.1), Vector3(x, 0.5, mid - length * 0.5 + length * float(k) / float(posts)), PieceLook._fine)

				PieceLook._solid(parent, Vector3(0.1, 1.0, length), Vector3(x, 0.5, mid))   # nobody walks off the side by mistake
		"sturdy":
			PieceLook._box(parent, Vector3(width, thick, length), Vector3(0.0, -thick * 0.5, mid), PieceLook._stone)   # grey cut stone, as the game's other stone pieces

			for side in [-1.0, 1.0]:
				var x: float = side * (width * 0.5 - 0.15)
				PieceLook._box(parent, Vector3(0.3, 0.5, length), Vector3(x, 0.25, mid), PieceLook._stone)   # low parapet
				PieceLook._solid(parent, Vector3(0.3, 0.5, length), Vector3(x, 0.25, mid))

				for end in [-1.0, 1.0]:   # a block over each joint, where a sloping ramp's parapet meets the level one (no gap shows)
					PieceLook._box(parent, Vector3(0.3, 0.6, 0.6), Vector3(x, 0.25, mid + end * length * 0.5), PieceLook._stone)
		"rustic":
			_timbers(parent, length, width, thick, mid)
		_:
			_logs(parent, length, width, thick, mid)

	PieceLook._solid(parent, Vector3(width, thick, length), Vector3(0.0, -thick * 0.5, mid))


# Round logs side by side, lashed with twine across each end and the middle: the Crude deck.
static func _logs(parent: Node3D, length: float, width: float, thick: float, mid: float) -> void:
	var count: int = maxi(int(round(width / thick)), 2)
	var r: float = width / float(count) * 0.5
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = length
	mesh.radial_segments = LOG_SIDES
	mesh.rings = 1

	for k in count:
		var log_node: MeshInstance3D = MeshInstance3D.new()
		log_node.mesh = mesh
		log_node.material_override = _log_mat
		log_node.rotation.x = PI * 0.5   # the cylinder's axis along Z
		log_node.position = Vector3(-width * 0.5 + r * (2.0 * float(k) + 1.0), -r, mid)
		parent.add_child(log_node)

	var ties: Array = [mid - (length * 0.5 - 0.2), mid + (length * 0.5 - 0.2)]

	if length > 3.0:
		ties.append(mid)

	for z in ties:
		PieceLook._box(parent, Vector3(width + 0.04, 0.05, 0.08), Vector3(0.0, 0.0, float(z)), _rope_mat)   # twine lashed over the logs


# Squared cedar timbers laid across two log stringers, a dark seam between them and a wooden pin head at each end: the Rustic deck, plainly
# hewn and thicker than the Crude one from the side.
static func _timbers(parent: Node3D, length: float, width: float, thick: float, mid: float) -> void:
	PieceLook._box(parent, Vector3(width, thick * 0.5, length), Vector3(0.0, -thick * 0.25, mid), PieceLook._cedar)   # the boards' top layer
	var seams: int = maxi(int(length / 0.35), 1)

	for k in range(1, seams):   # a dark seam every 35 cm across the deck
		PieceLook._box(parent, Vector3(width, 0.02, 0.03), Vector3(0.0, 0.0, mid - length * 0.5 + length * float(k) / float(seams)), PieceLook._cedar_dark)

	for side in [-1.0, 1.0]:
		PieceLook._box(parent, Vector3(0.3, thick * 0.5, length), Vector3(side * (width * 0.5 - 0.35), -thick * 0.75, mid), PieceLook._cedar_dark)   # stringer log under the boards
		PieceLook._box(parent, Vector3(0.1, 0.03, length - 0.1), Vector3(side * (width * 0.5 - 0.12), 0.0, mid), PieceLook._cedar_dark)   # the row of pin heads


# One support under the deck at z, `height` from the deck's underside down (1 m of it in the ground): a crib of stacked logs, a trestle of two
# posts and a brace, or a stone pier. Solid, so it stands in your way like the real thing.
static func _support(parent: Node3D, tier: String, height: float, width: float, thick: float, z: float) -> void:
	if height <= 0.0:
		return

	var y: float = -thick - height * 0.5

	match tier:
		"refined":
			for side in [-1.0, 1.0]:
				PieceLook._box(parent, Vector3(0.2, height, 0.2), Vector3(side * (width * 0.5 - 0.2), y, z), PieceLook._fine)

			PieceLook._box(parent, Vector3(width, 0.2, 0.25), Vector3(0.0, -thick - 0.1, z), PieceLook._frame)   # cap beam under the deck
			var brace: float = sqrt(pow(width - 0.4, 2.0) + height * height)
			PieceLook._box_rot(parent, Vector3(0.1, brace, 0.1), Vector3(0.0, y, z), Vector3(0.0, 0.0, atan2(width - 0.4, height)), PieceLook._frame)
			PieceLook._solid(parent, Vector3(width - 0.2, height, 0.25), Vector3(0.0, y, z))
		"sturdy":
			PieceLook._box(parent, Vector3(width + 0.4, height, 1.2), Vector3(0.0, y, z), PieceLook._stone)
			PieceLook._solid(parent, Vector3(width + 0.4, height, 1.2), Vector3(0.0, y, z))
		_:
			PieceLook._box(parent, Vector3(width, height, 1.6), Vector3(0.0, y, z), PieceLook._logs)   # a log crib: whole logs stacked crosswise
			PieceLook._solid(parent, Vector3(width, height, 1.6), Vector3(0.0, y, z))


static func _make_materials() -> void:
	if _log_mat != null:
		return

	PieceLook._materials()
	_log_mat = PieceLook._log
	_rope_mat = StandardMaterial3D.new()
	_rope_mat.albedo_color = ROPE
	_rope_mat.roughness = 1.0

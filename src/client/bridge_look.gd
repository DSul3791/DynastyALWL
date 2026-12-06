extends RefCounted

# How a bridge is drawn (Dave 5 Dec 2026, R-BUILD-BRIDGES; docs/design/BRIDGES.md; the shape in src/shared/bridge_rules.gd). Origin: the middle
# of the deck at its top; the deck runs along Z, the near ramp off +Z and the far ramp off -Z, each falling 1 in `slope` for its own length (ra, rb
# from the server, so every player draws the same bridge). The Crude bridge (the plan's Basic log-and-rope row): round logs lashed side by side,
# a rope lashing across each end and the middle. Deck and ramps are solid, so you walk up one ramp, over and down the other.

const BridgeRules := preload("res://src/shared/bridge_rules.gd")
const PieceLook := preload("res://src/client/piece_look.gd")
const LOG_SIDES := 8          # a round log's sides: enough to read round at walking distance, few triangles
const ROPE := Color(0.55, 0.45, 0.3)

static var _log_mat: StandardMaterial3D
static var _rope_mat: StandardMaterial3D


static func build(c: Dictionary, ra: float, rb: float) -> Node3D:
	_make_materials()
	var root: Node3D = Node3D.new()
	root.name = "Bridge"
	var length: float = BridgeRules.deck_m(c)
	var width: float = float(c.get("width_m", 2.0))
	var thick: float = float(c.get("thick_m", 0.3))
	_span(root, length, width, thick, 0.0)
	var fall: float = atan(1.0 / float(c.get("slope", 6.0)))

	for end in [[ra, 1.0], [rb, -1.0]]:
		if float(end[0]) <= 0.0:
			continue

		var ramp: Node3D = Node3D.new()
		ramp.position = Vector3(0.0, 0.0, float(end[1]) * length * 0.5)
		ramp.rotation.x = fall * float(end[1])   # +Z falls for the near ramp, -Z for the far one
		root.add_child(ramp)
		_span(ramp, float(end[0]), width, thick, float(end[0]) * 0.5 * float(end[1]))

	return root


# One run of logs `length` long across `width`, its top at y 0, centred at z `mid`, with lashings and one solid slab to walk on.
static func _span(parent: Node3D, length: float, width: float, thick: float, mid: float) -> void:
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

	PieceLook._solid(parent, Vector3(width, thick, length), Vector3(0.0, -thick * 0.5, mid))


static func _make_materials() -> void:
	if _log_mat != null:
		return

	PieceLook._materials()
	_log_mat = PieceLook._log
	_rope_mat = StandardMaterial3D.new()
	_rope_mat.albedo_color = ROPE
	_rope_mat.roughness = 1.0

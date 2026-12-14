extends SceneTree
# Headless check of the held pickaxe (Dave's reference picture, 2026-10-25). The pick mesh (basic_look.gd) has its haft along x (pommel at -x, eye at x = 0.27), its head
# along z (pick at +z, chisel at -z) and both ends bending toward the grip (-x), as in the reference. HELD_LOOK_TURN["pick"] holds it with the head vertical (points up and
# down, Dave: "held with the points up and down"; then "flip it 180 degrees so the pointy part is on the bottom"), the haft along +y. So, held, in third person and in first person (which only lean the model about the mount's X axis):
#   - the head runs up and down (z), the pick tip above and the chisel tip below the haft line;
#   - both ends bend toward the grip (-y) in the haft-and-head plane, none sideways (x), tips at the head centre's x within 1 cm;
#   - from the front (along the haft) the head is a straight bar: the head's centre line holds one x within 1 cm;
#   - the model has no roll about the haft (the head axis has no x part).
# On the ground (mesh frame) the same holds with the head along z and the bend toward -x.

const BasicLook := preload("res://src/client/basic_look.gd")
const HeldItem := preload("res://src/client/held_item.gd")
const DynastyArms := preload("res://src/client/character/dynasty_arms.gd")
const ModelFiles := preload("res://src/client/model_files.gd")

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok   ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	for id in ["iron_pickaxe", "steel_pickaxe"]:
		# The built pick shape (base_entry), not mesh_for: both picks have approved Meshy models (data/look/model_files.json "held", one surface), and where
		# the model is imported (Lane A since 4 Dec 2026) mesh_for gives the model; test_model_files checks that. The built shape still stands in wherever
		# the file is missing, so it is checked here on every machine.
		var mesh: Mesh = _built(id)
		var vertices: PackedVector3Array = PackedVector3Array()

		if not ModelFiles.held_look(id).is_empty():
			print("note ", id, ": its model is imported here; checking the built stand-in shape")

		for surface in mesh.get_surface_count():                                # the head is on its own metal surface, so read them all
			vertices.append_array(mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])

		_check(mesh.get_surface_count() == 2, id + ": two surfaces, wood and leather plus the metal head (%d)" % mesh.get_surface_count())

		if mesh.get_surface_count() < 2 or vertices.is_empty():   # the material and frame checks need the head surface: a fail, never a script error
			continue

		var head: StandardMaterial3D = mesh.surface_get_material(1) as StandardMaterial3D
		var haft_mat: StandardMaterial3D = mesh.surface_get_material(0) as StandardMaterial3D
		_check(head != null and haft_mat != null and head.metallic > 0.5 and haft_mat.metallic < 0.1, id + ": the head surface is metallic, the haft's is not")
		_check(mesh.surface_get_material(1) == _built(id).surface_get_material(1), id + ": the metal material is shared, not made per mesh")
		var turn: Basis = HeldItem.HELD_LOOK_TURN["pick"]
		_check_frame(id + " held", vertices, turn)
		_check_frame(id + " third person", vertices, HeldItem.third_hang_turn(0.4) * turn)   # a carried pick hangs head-down (BugsList 181)
		_check_frame(id + " first person", vertices, DynastyArms.handle_turn() * turn)   # the handle across the fist (held_item.gd _mount_model, QA #139)
		_check_frame(id + " ground", vertices, Basis.IDENTITY)

	print("pick axes: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The item's built shape from its own look row, as drawn where no model file is imported (test_tool_looks._look does the same).
func _built(id: String) -> Mesh:
	var def: Dictionary = BasicLook.base_entry(id)
	return BasicLook.mesh(str(def.get("shape", "")), Color.html(str(def.get("color", "#808080"))), float(def.get("size", 1.0)), def.get("bits", []))


# `basis` takes mesh space to the frame under test; the identity basis is the ground model itself (haft along x, head along z, bend toward -x).
func _check_frame(label: String, vertices: PackedVector3Array, basis: Basis) -> void:
	var head_axis: Vector3 = basis * Vector3(0.0, 0.0, 1.0)         # mesh z: the head's length, pick end positive
	var bend: Vector3 = basis * Vector3(-1.0, 0.0, 0.0)             # mesh -x: toward the grip
	var haft: Vector3 = basis * Vector3(1.0, 0.0, 0.0)              # mesh x: handle to head
	var side: Vector3 = basis * Vector3(0.0, 1.0, 0.0)              # mesh y: the sideways direction (out of the haft-and-head plane)
	var pick: Vector3 = _mean_where(vertices, 2, _extreme(vertices, 2, true), basis)
	var chisel: Vector3 = _mean_where(vertices, 2, _extreme(vertices, 2, false), basis)
	var eye: Vector3 = basis * Vector3(0.27, 0.0, 0.0)
	var pick_bend: float = (pick - eye).dot(bend)
	var chisel_bend: float = (chisel - eye).dot(bend)
	var pick_side: float = (pick - eye).dot(side)
	var chisel_side: float = (chisel - eye).dot(side)
	print(label, " head axis ", head_axis, " bend ", bend, " haft ", haft, " | pick tip bend %.3f side %.3f, chisel tip bend %.3f side %.3f" % [pick_bend, pick_side, chisel_bend, chisel_side])
	_check(absf(head_axis.dot(haft)) < 0.001 and absf(head_axis.dot(side)) < 0.001, label + ": the head axis is square to the haft and in the haft-and-head plane (no roll)")
	_check(pick_bend > 0.015 and chisel_bend > 0.015 and pick_bend < 0.05 and chisel_bend < 0.05, label + ": both ends bend gently toward the grip, 1.5 to 5 cm (%.3f, %.3f)" % [pick_bend, chisel_bend])
	_check(absf(pick_side) < 0.01 and absf(chisel_side) < 0.01, label + ": neither end bends sideways (%.4f, %.4f, limit 0.01)" % [pick_side, chisel_side])
	_check(absf(pick_bend - chisel_bend) < 0.03, label + ": the two ends bend by a similar amount")

	if label.ends_with(" held"):
		_check(head_axis.z < -0.999, label + ": the head stands vertical, pick end down (axis z %.3f)" % head_axis.z)
		_check(pick.z < -0.2 and chisel.z > 0.2, label + ": the pointed pick tip is below and the chisel tip above the haft line (z %.2f, %.2f)" % [pick.z, chisel.z])
		_check(pick.z < chisel.z, label + ": pick tip below chisel tip")
		_check(absf(pick.z + chisel.z) < 0.05, label + ": the collar sits near the middle of the head (tips %.2f down, %.2f up)" % [-pick.z, chisel.z])

	var low: float = 1e9
	var high: float = -1e9

	for v in vertices:
		if v.x > 0.2 and absf(v.z) < 0.04:
			var w: float = (basis * v).dot(side)
			low = minf(low, w)
			high = maxf(high, w)

	_check(high - low < 0.1, label + ": the head block is a thin bar (sideways extent %.3f)" % (high - low))


func _extreme(points: PackedVector3Array, axis: int, high: bool) -> float:
	var best: float = -1e9 if high else 1e9

	for p in points:
		best = maxf(best, p[axis]) if high else minf(best, p[axis])

	return best


func _mean_where(points: PackedVector3Array, axis: int, value: float, basis: Basis) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	var count: int = 0

	for p in points:
		if absf(p[axis] - value) < 0.0006:
			sum += basis * p
			count += 1

	return sum / maxf(float(count), 1.0)

extends SceneTree

# Log ends (Dave 1 Jan 2027: "some of the ends dont match the diameter of the actual logs"; they read as hollow pipes): each cut face of a lying
# log is built from the side's own end ring, so its edge is the side's edge at both ends, for every size; the face is one plain cut-wood texture.
#   godot --headless --path . --script res://src/worldgen/tools/test_log_ends.gd

const InventoryView := preload("res://src/client/inventory_view.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


# The largest distance from the x axis of the points at x = at.
func _radius_at(verts: PackedVector3Array, at: float) -> float:
	var r: float = -1.0

	for v in verts:
		if absf(v.x - at) < 0.001:
			r = maxf(r, Vector2(v.y, v.z).length())

	return r


# The set of rounded (y, z) points at x = at.
func _ring_at(verts: PackedVector3Array, at: float) -> Dictionary:
	var out: Dictionary = {}

	for v in verts:
		if absf(v.x - at) < 0.001:
			out[Vector2i(roundi(v.y * 10000.0), roundi(v.z * 10000.0))] = true

	return out


func _init() -> void:
	for dims in [[0.28, 0.22, 3.0], [0.5, 0.4, 3.0], [0.15, 0.12, 1.5], [0.3, 0.3, 2.0]]:
		var r0: float = dims[0]
		var r1: float = dims[1]
		var half: float = float(dims[2]) * 0.5
		var side: PackedVector3Array = InventoryView.log_side(r0, r1, float(dims[2]))[Mesh.ARRAY_VERTEX]
		var caps: PackedVector3Array = InventoryView.log_caps(side, half)[Mesh.ARRAY_VERTEX]
		var tag: String = "r0 %.2f r1 %.2f" % [r0, r1]
		_check(absf(_radius_at(side, half) - r0) < 0.001 and absf(_radius_at(side, -half) - r1) < 0.001, tag + ": the butt r0 is at +x, the top r1 at -x")
		_check(absf(_radius_at(caps, half) - _radius_at(side, half)) < 0.0005 and absf(_radius_at(caps, -half) - _radius_at(side, -half)) < 0.0005, tag + ": each cap is as wide as the side at its end")
		var ok_ring: bool = true

		for at in [half, -half]:
			var side_ring: Dictionary = _ring_at(side, at)
			var cap_ring: Dictionary = _ring_at(caps, at)
			cap_ring.erase(Vector2i.ZERO)
			ok_ring = ok_ring and side_ring.size() == InventoryView.LOG_SIDES and cap_ring.size() == side_ring.size() and side_ring.keys().all(func(k: Vector2i) -> bool: return cap_ring.has(k))

		_check(ok_ring, tag + ": each cap's edge is the side's own end ring (%d points)" % InventoryView.LOG_SIDES)

	_check(InventoryView.LOG_SIDES >= 16, "log ends are round (%d sides)" % InventoryView.LOG_SIDES)
	var face: ArrayMesh = InventoryView.cut_face(0.3, 64)
	_check(face.get_surface_count() == 1 and absf(_radius_at_y(face) - 0.3) < 0.001, "a stump's cut face is as wide as its drum top")
	_check(ResourceLoader.exists("res://assets/trees/log_end.png"), "the cut-wood face texture is in the project")
	print("test_log_ends: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)


func _radius_at_y(mesh: ArrayMesh) -> float:
	var r: float = 0.0

	for v in (mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
		r = maxf(r, Vector2(v.x, v.z).length())

	return r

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


# True when every triangle is clockwise seen from the side its normal points to (Godot's front face), so it is lit from that side.
func _wound_out(arrays: Array) -> bool:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]

	for i in range(0, v.size(), 3):
		if (v[i + 2] - v[i]).cross(v[i + 1] - v[i]).dot(n[i]) <= 0.0:
			return false

	return true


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
		var cap_arrays: Array = InventoryView.log_caps(side, half)
		var caps: PackedVector3Array = cap_arrays[Mesh.ARRAY_VERTEX]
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
		_check(_wound_out(cap_arrays), tag + ": both caps face out (lit from their own side)")

	# The drawn log itself (the pile, loose and felled logs share it): its caps match its side at both ends of its 3 m.
	var view: Node = InventoryView.new()
	var log_mesh: ArrayMesh = view.call("_log_mesh", "log")
	view.free()
	var drawn_side: PackedVector3Array = log_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var drawn_caps: Array = log_mesh.surface_get_arrays(1)
	var dv: PackedVector3Array = drawn_caps[Mesh.ARRAY_VERTEX]
	_check(log_mesh.get_surface_count() == 2 and absf(_radius_at(dv, 1.5) - _radius_at(drawn_side, 1.5)) < 0.0005 and absf(_radius_at(dv, -1.5) - _radius_at(drawn_side, -1.5)) < 0.0005 and _radius_at(dv, 1.5) > _radius_at(dv, -1.5), "the drawn 3 m log: caps as wide as its side at both ends (butt %.3f, top %.3f)" % [_radius_at(dv, 1.5), _radius_at(dv, -1.5)])
	_check(_wound_out(drawn_caps), "the drawn log's caps face out")
	_check(InventoryView.LOG_SIDES >= 16, "log ends are round (%d sides)" % InventoryView.LOG_SIDES)
	var face: ArrayMesh = InventoryView.cut_face(0.3, 64)
	_check(face.get_surface_count() == 1 and absf(_radius_at_y(face) - 0.3) < 0.001, "a stump's cut face is as wide as its drum top")
	_check(_wound_out(face.surface_get_arrays(0)), "a stump's cut face faces up")
	_check(InventoryView.cut_end_material().albedo_texture != null, "the cut-wood face texture loads")
	print("test_log_ends: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)


func _radius_at_y(mesh: ArrayMesh) -> float:
	var r: float = 0.0

	for v in (mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
		r = maxf(r, Vector2(v.x, v.z).length())

	return r

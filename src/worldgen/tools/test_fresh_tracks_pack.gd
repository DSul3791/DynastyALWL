extends SceneTree

# Fresh tracks drawn in one MultiMesh buffer write (fresh_tracks.gd pack; client loop search 1 Jan 2027, CLIENT_LOOPS_1JAN.md item 9): each print's
# 16 floats are its transform by rows (the same Transform3D the old per-print calls set: turned along its heading, 12 mm over the ground) and its
# colour (the tint at alpha times its fade).
#   godot --headless --path . --script res://src/worldgen/tools/test_fresh_tracks_pack.gd      Prints "Test done: N pass, N fail".

const FreshTracks := preload("res://src/client/fresh_tracks.gd")

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	var rows: Array = [[Vector3(1.0, 2.0, 3.0), 0.0, 1.0], [Vector3(-4.0, 0.5, 7.0), 1.2, 0.5], [Vector3(10.0, -1.0, -2.0), -2.5, 0.25]]
	var tint := Color(0.3, 0.2, 0.1)
	var buf: PackedFloat32Array = FreshTracks.pack(rows, tint, 0.8)
	check(buf.size() == rows.size() * 16, "16 floats a print (%d)" % buf.size())
	var worst: float = 0.0

	for n in rows.size():
		var row: Array = rows[n]
		var want := Transform3D(Basis(Vector3.UP, PI * 0.5 - float(row[1])), (row[0] as Vector3) + Vector3(0.0, 0.012, 0.0))   # as the per-print calls set it
		var i: int = n * 16
		var got := Transform3D(Basis(Vector3(buf[i], buf[i + 4], buf[i + 8]), Vector3(buf[i + 1], buf[i + 5], buf[i + 9]), Vector3(buf[i + 2], buf[i + 6], buf[i + 10])), Vector3(buf[i + 3], buf[i + 7], buf[i + 11]))

		for k in 3:
			worst = maxf(worst, (got.basis[k] - want.basis[k]).length())

		worst = maxf(worst, (got.origin - want.origin).length())
		check(is_equal_approx(buf[i + 12], tint.r) and is_equal_approx(buf[i + 13], tint.g) and is_equal_approx(buf[i + 14], tint.b) and is_equal_approx(buf[i + 15], 0.8 * float(row[2])), "print %d: its colour is the tint at alpha times its fade" % n)

	check(worst < 0.0001, "every print's transform is the one the per-print calls set (worst %.6f)" % worst)
	check(FreshTracks.pack([], tint, 0.8).is_empty(), "no prints: an empty buffer")

	# Drawn: 1,500 prints go into the node in one write, and its count follows them.
	var tracks = FreshTracks.new()
	get_root().add_child(tracks)
	var many: Array = []

	for n in 1500:
		many.append([Vector3(float(n % 40), 0.0, n / 40.0), float(n) * 0.01, 1.0])

	tracks._fill("hoof", many)
	check((tracks._nodes["hoof"] as MultiMeshInstance3D).multimesh.instance_count == 1500, "1,500 prints drawn")
	tracks._fill("hoof", many.slice(0, 10))
	var mm: MultiMesh = (tracks._nodes["hoof"] as MultiMeshInstance3D).multimesh
	check(mm.instance_count == 10, "and 10 after most faded")

	if mm.buffer.is_empty():
		print("  (this renderer keeps no MultiMesh buffer: the written buffer is not read back)")
	else:
		check(mm.buffer == FreshTracks.pack(many.slice(0, 10), FreshTracks.PRINT_COLOR, float(tracks.cfg.get("alpha", 0.85))), "the node holds the packed prints")
	tracks.queue_free()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

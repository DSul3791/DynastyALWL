extends SceneTree

# Later feature warm record passes (perf thread 1 Jan 2027, /mnt/project-files/lane2/perf/WORLD_LOAD_STUTTER.md): record() ran once, at
# the first world draw, so a town reached later was never warmed at the next join. record_step walks the world again in slices:
#   - nothing happens before record() ran (the join);
#   - a pass writes the materials first seen after the join, one file a frame, and only new ones;
#   - a node freed while a pass walks is skipped;
#   - no one call costs more than a slice (limit 20 ms headless, for a 0.5 ms walk slice).
# The files it writes are deleted at the end.
#   godot --headless --path . --script res://src/worldgen/tools/test_warm_pass.gd      Prints "Test done: N pass, N fail".

const FeatureWarm := preload("res://src/client/feature_warm.gd")

var passes: int = 0
var failures: int = 0
var _plain: StandardMaterial3D = StandardMaterial3D.new()


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	var world: Node3D = Node3D.new()
	get_root().add_child(world)
	var before: Dictionary = _files()
	var list_before: String = FileAccess.get_file_as_string(FeatureWarm.MODEL_LIST) if FileAccess.file_exists(FeatureWarm.MODEL_LIST) else ""

	if before.size() >= FeatureWarm.MAX_FILES - 2:
		print("test_warm_pass: %d files on file already (the cap is %d): the write checks are skipped" % [before.size(), FeatureWarm.MAX_FILES])

	for _n in 2000:   # a town's worth of plain pieces to walk
		var piece: Node3D = Node3D.new()
		piece.add_child(_piece(""))
		world.add_child(piece)

	var fresh: MeshInstance3D = _piece("// test_warm_pass %d" % Time.get_ticks_usec())   # a material no earlier join recorded
	world.add_child(fresh)
	var doomed: Node3D = Node3D.new()
	doomed.add_child(_piece(""))
	world.add_child(doomed)

	FeatureWarm.record_step(world)
	check(FeatureWarm._pass_stack.is_empty(), "nothing happens before record() ran")

	FeatureWarm._passes_on = true
	FeatureWarm._pass_next_msec = 0
	FeatureWarm.record_step(world)
	check(not FeatureWarm._pass_stack.is_empty() or before.size() >= FeatureWarm.MAX_FILES, "a pass starts once due")
	FeatureWarm._pass_stack.append(doomed)
	doomed.free()   # freed while it waits in the pass's stack

	var worst_usec: int = 0
	var walk_calls: int = 0

	for _k in 20000:
		var walking: bool = not FeatureWarm._pass_stack.is_empty()
		var t0: int = Time.get_ticks_usec()
		FeatureWarm.record_step(world)
		worst_usec = maxi(worst_usec, Time.get_ticks_usec() - t0)
		walk_calls += 1 if walking else 0

		if FeatureWarm._pass_stack.is_empty() and FeatureWarm._pass_write.is_empty():
			break

	check(FeatureWarm._pass_stack.is_empty() and FeatureWarm._pass_write.is_empty(), "the pass ends")
	var added: Array = _files().keys().filter(func(file: String) -> bool: return not before.has(file))
	var expected: String = "%s.tres" % FeatureWarm._signature(fresh.material_override).md5_text()
	check(added.has(expected) or before.size() >= FeatureWarm.MAX_FILES - 2, "the pass writes the material first seen after the join (%d new files)" % added.size())
	check(walk_calls > 1 or before.size() >= FeatureWarm.MAX_FILES, "the walk of 4,000 nodes is spread over frames (%d calls)" % walk_calls)
	check(worst_usec < 20000, "no call costs more than a slice (worst %.1f ms)" % (float(worst_usec) / 1000.0))
	check(FeatureWarm._pass_next_msec > Time.get_ticks_msec(), "the next pass waits PASS_EVERY_MS")
	FeatureWarm._pass_next_msec = 0   # a second pass at once: every material is on file now
	var count: int = _files().size()

	for _k in 20000:
		FeatureWarm.record_step(world)

		if FeatureWarm._pass_stack.is_empty() and FeatureWarm._pass_write.is_empty() and FeatureWarm._pass_next_msec > 0:
			break

	check(_files().size() == count and FeatureWarm._pass_written == 0, "a second pass writes nothing already on file (%d written)" % FeatureWarm._pass_written)
	FeatureWarm.pass_reset()
	check(not FeatureWarm._passes_on and FeatureWarm._pass_found.is_empty(), "leaving the world stops the passes and lets go of their materials")
	added = _files().keys().filter(func(file: String) -> bool: return not before.has(file))

	for file in added:
		DirAccess.remove_absolute(FeatureWarm.DIR + str(file))

	if list_before == "":
		DirAccess.remove_absolute(FeatureWarm.MODEL_LIST)
	else:
		var out: FileAccess = FileAccess.open(FeatureWarm.MODEL_LIST, FileAccess.WRITE)
		out.store_string(list_before)
		out.close()

	world.queue_free()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _piece(code: String) -> MeshInstance3D:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()

	if code != "":
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = Shader.new()
		material.shader.code = "shader_type spatial;\n" + code + "\nvoid fragment() { ALBEDO = vec3(0.5); }\n"
		mesh.material_override = material
	else:
		mesh.material_override = _plain

	return mesh


func _files() -> Dictionary:
	var out: Dictionary = {}
	DirAccess.make_dir_recursive_absolute(FeatureWarm.DIR)

	for file in DirAccess.get_files_at(FeatureWarm.DIR):
		out[file] = true

	return out

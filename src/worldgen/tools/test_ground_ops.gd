extends SceneTree

# Saved ground edits as an operation log (tech/SAVED_GROUND_EDITS_DESIGN.md): dig and fill replay
# over a generated block, the log survives a restart and a torn last record, a dig already covered
# is dropped, a busy block takes no more, and what a block costs to make with 0, 20 and 200 ops.
#   godot --headless --path . --script res://src/worldgen/tools/test_ground_ops.gd

const GroundOps := preload("res://src/stream/ground_ops.gd")
const WaterSim := preload("res://src/water/water_sim.gd")
const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# A block of flat ground: solid (negative) below y 8, air above.
func _ground_block() -> VoxelBuffer:
	var buffer: VoxelBuffer = Layout.make_buffer(16)

	for z in range(16):
		for y in range(16):
			for x in range(16):
				buffer.set_voxel_f(float(y) - 8.0 + 0.5, x, y, z, Layout.CHANNEL_SDF)
				buffer.set_voxel(1 if y < 8 else 0, x, y, z, Layout.CHANNEL_SOIL)

	return buffer


func _init() -> void:
	var dir: String = ProjectSettings.globalize_path("user://test_ground_ops")
	DirAccess.make_dir_recursive_absolute(dir)
	var path: String = dir + "/ground_ops.bin"
	DirAccess.remove_absolute(path)
	var ops = GroundOps.new()
	_check(ops.open(path) == "", "a new log opens")
	var block: Vector3i = Vector3i(2, 0, 3)
	var centre: Vector3 = Vector3(2 * 16 + 8, 7.0, 3 * 16 + 8)
	var touched: Array = ops.add(GroundOps.KIND_DIG, 0, centre, 2.0)
	_check(touched.has(block) and ops.count == 1, "a dig is saved and names its block")
	_check(GroundOps.blocks_of(Vector3(2 * 16 + 15.5, 7.0, 3 * 16 + 8), 2.0).size() >= 2, "a dig at a block edge reaches the next block too (tile borders)")

	var buffer: VoxelBuffer = _ground_block()
	ops.apply(buffer, block)
	_check(buffer.get_voxel_f(8, 7, 8, Layout.CHANNEL_SDF) > 0.0 and buffer.get_voxel_f(0, 0, 0, Layout.CHANNEL_SDF) < 0.0, "the dig opens the ground and leaves the rest")

	_check(ops.add(GroundOps.KIND_DIG, 0, centre + Vector3(0.3, 0, 0), 1.0).is_empty() and ops.coalesced == 1, "a dig inside an earlier dig is dropped")

	var first_small: Array = ops.add(GroundOps.KIND_DIG, 0, centre + Vector3(0.0, 0.0, 6.0), 0.9)
	var n_before: int = ops.count
	_check(not first_small.is_empty() and ops.add(GroundOps.KIND_DIG, 0, centre + Vector3(0.0, 0.0, 6.0), 0.9).is_empty() and ops.count == n_before, "the same 0.9 m dig twice is saved once (32-bit radius rounding)")
	ops.add(GroundOps.KIND_FILL, 5, centre, 1.0)
	buffer = _ground_block()
	ops.apply(buffer, block)
	_check(buffer.get_voxel_f(8, 7, 8, Layout.CHANNEL_SDF) < 0.0 and buffer.get_voxel(8, 7, 8, Layout.CHANNEL_SOIL) == 5, "a fill fills it again with its soil")
	_check(not ops.add(GroundOps.KIND_DIG, 0, centre + Vector3(0.2, 0, 0), 1.0).is_empty(), "a dig after a fill is not covered by the dig before it")

	# Restart: the log reads back the same; a torn last record is ignored.
	var count: int = ops.count
	ops = null
	var file: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE)
	file.seek_end()
	file.store_buffer(PackedByteArray([1, 2, 3, 4, 5]))
	file.close()
	var again = GroundOps.new()
	_check(again.open(path) == "" and again.count == count, "the log survives a restart and a torn last record (%d ops)" % again.count)
	var replay: VoxelBuffer = _ground_block()
	again.apply(replay, block)
	_check(replay.get_voxel_f(8, 7, 8, Layout.CHANNEL_SDF) > 0.0, "the saved operations replay to the same ground")
	again.add(GroundOps.KIND_DIG, 0, Vector3(40, 5, 40), 1.0)
	var third = GroundOps.new()
	_check(third.open(path) == "" and third.count == count + 1, "appending after a torn record keeps the log whole")

	# A DIGS1 log from the first shovel digging is read and upgraded.
	var old_path: String = dir + "/old_digs.dat"
	DirAccess.remove_absolute(old_path + ".v1")
	var old: FileAccess = FileAccess.open(old_path, FileAccess.WRITE)
	old.store_buffer("DIGS1".to_ascii_buffer())
	old.store_buffer(PackedFloat32Array([40.0, 5.0, 40.0, 0.9, 41.0, 5.0, 40.0, 0.9]).to_byte_array())
	old.close()
	var upgraded = GroundOps.new()
	_check(upgraded.open(old_path) == "" and upgraded.count == 2 and FileAccess.file_exists(old_path + ".v1"), "a DIGS1 log is read and the old file kept")
	upgraded = null
	var reread = GroundOps.new()
	_check(reread.open(old_path) == "" and reread.count == 2 and FileAccess.get_file_as_bytes(old_path).slice(0, 5).get_string_from_ascii() == "DIGS2", "...and rewritten as DIGS2")

	# The cap: a block with 600 operations takes no more.
	var busy = GroundOps.new()
	DirAccess.remove_absolute(dir + "/busy.bin")
	busy.open(dir + "/busy.bin")
	var accepted: int = 0

	for n in range(700):
		@warning_ignore("integer_division")
		var spot: Vector3 = Vector3(2.0 + float(n % 12), 4.0 + float(n / 12 % 4) * 0.01, 2.0 + float(n / 12) * 0.1)
		accepted += 0 if busy.add(GroundOps.KIND_FILL if n % 2 == 0 else GroundOps.KIND_DIG, 1, spot, 0.6).is_empty() else 1

	_check(busy.ops_in(Vector3i(0, 0, 0)) <= GroundOps.MAX_PER_BLOCK and busy.rejected > 0, "a block holds at most %d operations (%d taken, %d refused)" % [GroundOps.MAX_PER_BLOCK, accepted, busy.rejected])

	# What a block costs with 0, 20 and 200 operations (the replay over an already generated block).
	for want in [0, 20, 200]:
		var timing = GroundOps.new()
		DirAccess.remove_absolute(dir + "/timing.bin")
		timing.open(dir + "/timing.bin")
		var made: int = 0
		@warning_ignore("confusable_local_declaration")
		var n: int = 0

		while made < want and n < 5000:
			@warning_ignore("integer_division")
			var spot: Vector3 = Vector3(1.5 + float(n % 13), 6.0 + float(n / 13 % 4), 1.5 + float(n / 52 % 13))
			n += 1

			if not timing.add(GroundOps.KIND_DIG if n % 3 != 0 else GroundOps.KIND_FILL, 1, spot, 3.0).is_empty():
				made += 1

		var t0: int = Time.get_ticks_usec()
		var rebuilt: VoxelBuffer = _ground_block()
		timing.apply(rebuilt, Vector3i(0, 0, 0))
		print("     block with %d ops: %.2f ms" % [timing.ops_in(Vector3i(0, 0, 0)), float(Time.get_ticks_usec() - t0) / 1000.0])

	# Reset all terrain edits: the log empties, blocks come back as baked, and a reopened log stays empty.
	var wipe = GroundOps.new()
	wipe.open(dir + "/wipe.bin")
	wipe.add(GroundOps.KIND_DIG, 0, centre, 2.0)
	wipe.add(GroundOps.KIND_FILL, 5, centre, 1.0)
	ops = wipe
	_check(ops.count > 0 and ops.reset() == "" and ops.count == 0 and not ops.has_ops(block), "reset forgets every dig and fill")
	buffer = _ground_block()
	ops.apply(buffer, block)
	_check(buffer.get_voxel_f(8, 7, 8, Layout.CHANNEL_SDF) < 0.0, "after reset the block is untouched ground")
	ops.add(GroundOps.KIND_DIG, 0, centre, 2.0)
	var reopened = GroundOps.new()
	_check(reopened.open(dir + "/wipe.bin") == "" and reopened.count == 1, "a new dig after reset is saved on a clean log")

	# Makers (design/TOWN_RESET_PLAN.md 4.1): the old shape byte holds the town number; an old log (byte 0) reads as players' edits;
	# the maker survives a restart and the cut back to the last whole save; a number past MAKER_MAX saves 0.
	var makers = GroundOps.new()
	DirAccess.remove_absolute(dir + "/makers.bin")
	makers.open(dir + "/makers.bin")
	makers.add(GroundOps.KIND_DIG, 0, Vector3(100, 5, 100), 1.0)
	makers.add(GroundOps.KIND_FILL, 5, Vector3(140, 5, 100), 1.0, 3)
	makers.add(GroundOps.KIND_DIG, 0, Vector3(180, 5, 100), 1.0, 300)
	makers.add(GroundOps.KIND_DIG, 0, Vector3(220, 5, 100), 1.0, 7)
	var raw: PackedByteArray = FileAccess.get_file_as_bytes(dir + "/makers.bin")
	_check(raw.size() == 5 + 4 * GroundOps.RECORD_BYTES and raw.decode_u8(5 + 5) == 0 and raw.decode_u8(5 + GroundOps.RECORD_BYTES + 5) == 3, "the maker is the record's sixth byte (0 for a player)")
	_check(makers.maker_of(0) == 0 and makers.maker_of(1) == 3 and makers.maker_of(2) == 0 and makers.maker_of(3) == 7, "makers kept in memory; a town past %d saves 0" % GroundOps.MAKER_MAX)
	makers = null
	var makers2 = GroundOps.new()
	_check(makers2.open(dir + "/makers.bin") == "" and makers2.maker_of(1) == 3 and makers2.maker_of(3) == 7 and makers2.maker_of(0) == 0, "makers survive a restart")
	makers2 = null
	var makers3 = GroundOps.new()
	_check(makers3.open(dir + "/makers.bin", 2) == "" and makers3.count == 2 and makers3.maker_of(1) == 3, "a cut back to the last whole save keeps the makers")
	makers3.add(GroundOps.KIND_DIG, 0, Vector3(260, 5, 100), 1.0, 4)
	makers3 = null
	var makers4 = GroundOps.new()
	_check(makers4.open(dir + "/makers.bin") == "" and makers4.count == 3 and makers4.maker_of(2) == 4, "a maker appended after the cut back reads back")
	_check(reread.maker_of(0) == 0 and reread.maker_of(1) == 0, "an upgraded DIGS1 log has no makers")

	# The water's ground follows saved digs and fills (replayed at server start).
	var n: int = 9
	var flat: PackedFloat32Array = PackedFloat32Array()
	flat.resize(n * n)
	flat.fill(10.0)
	var sim = WaterSim.new()
	sim.setup(n, 8.0, flat)
	var changed: int = sim.dig(Vector3(32.0, 10.0, 32.0), 2.5, Vector2.ZERO)
	_check(changed > 0 and sim.ground[4 * n + 4] < 10.0, "a saved dig lowers the water's ground")
	changed = sim.fill(Vector3(32.0, 9.0, 32.0), 3.0, Vector2.ZERO)
	_check(changed > 0 and sim.ground[4 * n + 4] > 10.0, "a saved fill raises the water's ground")

	# Audit perf #2: the column read gives exactly the edits floor_below keeps from the 12 m ball, oldest first, at a busy landing.
	var landing = GroundOps.new()
	var brng := RandomNumberGenerator.new()
	brng.seed = 11

	for i in 5000:
		landing.add(brng.randi_range(0, 1), 0, Vector3(brng.randf_range(0.0, 40.0), brng.randf_range(8.0, 11.0), brng.randf_range(0.0, 40.0)), brng.randf_range(0.6, 2.0))

	var col_same: int = 0
	var col_met: int = 0

	for i in 300:
		var at := Vector3(brng.randf_range(-2.0, 42.0), brng.randf_range(9.0, 14.0), brng.randf_range(-2.0, 42.0))
		var old_col: Array = landing.edits_near(Vector3(at.x, at.y - 12.0, at.z), 12.0).filter(func(op): return (op[1].x - at.x) * (op[1].x - at.x) + (op[1].z - at.z) * (op[1].z - at.z) <= (float(op[2]) + 0.001) * (float(op[2]) + 0.001))
		var new_col: Array = landing.edits_column(at)
		col_same += 1 if old_col == new_col else 0
		col_met += 1 if not new_col.is_empty() else 0

	# The same across blocks up and down: edits from -40 to 40 m high, up to 3 m wide, looks from high above to deep down.
	var tall = GroundOps.new()

	for i in 4000:
		tall.add(brng.randi_range(0, 1), 0, Vector3(brng.randf_range(-20.0, 20.0), brng.randf_range(-40.0, 40.0), brng.randf_range(-20.0, 20.0)), brng.randf_range(0.5, 3.0))

	for i in 300:
		var at := Vector3(brng.randf_range(-22.0, 22.0), brng.randf_range(-30.0, 50.0), brng.randf_range(-22.0, 22.0))
		var old_col: Array = tall.edits_near(Vector3(at.x, at.y - 12.0, at.z), 12.0).filter(func(op): return (op[1].x - at.x) * (op[1].x - at.x) + (op[1].z - at.z) * (op[1].z - at.z) <= (float(op[2]) + 0.001) * (float(op[2]) + 0.001))
		var new_col: Array = tall.edits_column(at)
		col_same += 1 if old_col == new_col else 0
		col_met += 1 if not new_col.is_empty() else 0

	_check(col_same == 600 and col_met > 250, "the column read gives the same edits, in order, as the 12 m ball read, at a landing and across blocks up and down (%d of 600 same, %d with edits; %d + %d edits)" % [col_same, col_met, landing.count, tall.count])

	print("ground ops: %d failures" % failures)
	quit(1 if failures > 0 else 0)

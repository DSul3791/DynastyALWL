extends SceneTree

# Two players see the same ground after digs and a garden's levelling (Dave's play test, 3 Dec 2026: Dave tilled a garden beside ground he had
# dug; his friend saw a deep pit there where the server had level ground, until he left and joined again).
# 1. The edits as clients take them (src/client/ground_edit_apply.gd): the server's ground (ground_ops.gd apply_op, in order), client A with all
#    the ground loaded, client B standing off with only part of the edits' ground loaded (the edge of its finest ground), and client C joining
#    halfway with only part loaded. Every edit goes to every client in order, as the server sends them; the blocks a client had not loaded come
#    from the server later. All three must end voxel for voxel the same as the server. Before the fix B and C skipped every edit whose box was
#    only partly loaded, and their loaded blocks kept the ground from before it.
# 2. The stream (network_voxel_stream.gd): a block asked for before an edit there and answered after it is not used (it may be the ground from
#    before the edit); it is asked for again.
#   godot --headless --path . --script res://src/worldgen/tools/test_ground_edit_sync.gd

const GroundOps := preload("res://src/stream/ground_ops.gd")
const Apply := preload("res://src/client/ground_edit_apply.gd")
const StreamScript := preload("res://src/stream/network_voxel_stream.gd")

const SIZE := Vector3i(64, 48, 64)
const GROUND_Y := 20.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


# A client's ground: a VoxelBuffer standing in for the terrain, with only some 16 m blocks loaded. Its do_sphere is the server's rule, as the
# real Voxel Tools sphere edit gave the same ground as the server for an edit wholly on loaded ground (Dave's own view matched the server).
class FakeTool:
	extends RefCounted
	const LIMIT := Vector3i(64, 48, 64)
	const Ops := preload("res://src/stream/ground_ops.gd")
	var buffer: VoxelBuffer
	var loaded: Callable   # (block: Vector3i) -> bool
	var channel: int = 0
	var mode: int = 0

	func is_area_editable(box: AABB) -> bool:
		var a: Vector3i = Vector3i(box.position.floor())
		var b: Vector3i = Vector3i(box.end.floor())

		if a.x < 0 or a.y < 0 or a.z < 0 or b.x >= LIMIT.x or b.y >= LIMIT.y or b.z >= LIMIT.z:
			return false

		for bz in range(floori(a.z / 16.0), floori(b.z / 16.0) + 1):
			for by in range(floori(a.y / 16.0), floori(b.y / 16.0) + 1):
				for bx in range(floori(a.x / 16.0), floori(b.x / 16.0) + 1):
					if not bool(loaded.call(Vector3i(bx, by, bz))):
						return false
		return true

	func get_voxel_f(at: Vector3i) -> float:
		return buffer.get_voxel_f(at.x, at.y, at.z, VoxelBuffer.CHANNEL_SDF)

	func set_voxel_f(at: Vector3i, v: float) -> void:
		assert(bool(loaded.call(Vector3i((Vector3(at) / 16.0).floor()))), "an edit wrote ground that is not loaded")
		buffer.set_voxel_f(v, at.x, at.y, at.z, VoxelBuffer.CHANNEL_SDF)

	func do_sphere(center: Vector3, radius: float) -> void:
		Ops.apply_op(buffer, Vector3.ZERO, Ops.KIND_FILL if mode == VoxelTool.MODE_ADD else Ops.KIND_DIG, 0, center, radius)


func _ground() -> VoxelBuffer:
	var buffer: VoxelBuffer = VoxelBuffer.new()
	buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buffer.create(SIZE.x, SIZE.y, SIZE.z)

	for z in range(SIZE.z):
		for y in range(SIZE.y):
			for x in range(SIZE.x):
				buffer.set_voxel_f(float(y) - GROUND_Y, x, y, z, VoxelBuffer.CHANNEL_SDF)   # above 0 is air, as the server's

	return buffer


func _client(loaded: Callable, from: VoxelBuffer = null) -> FakeTool:
	var tool = FakeTool.new()
	tool.buffer = _ground() if from == null else _copy(from)
	tool.loaded = loaded
	return tool


func _copy(from: VoxelBuffer) -> VoxelBuffer:
	var out: VoxelBuffer = _ground()
	out.copy_channel_from(from, VoxelBuffer.CHANNEL_SDF)
	return out


# The blocks a client had not loaded come from the server with every edit in them.
func _load_rest(tool, server: VoxelBuffer) -> void:
	for z in range(SIZE.z):
		for y in range(SIZE.y):
			for x in range(SIZE.x):
				if not bool(tool.loaded.call(Vector3i(floori(x / 16.0), floori(y / 16.0), floori(z / 16.0)))):
					tool.buffer.set_voxel_f(server.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF), x, y, z, VoxelBuffer.CHANNEL_SDF)


# The largest difference from the server's ground, and where.
func _worst(tool, server: VoxelBuffer) -> Array:
	var worst: float = 0.0
	var at: Vector3i = Vector3i.ZERO

	for z in range(SIZE.z):
		for y in range(SIZE.y):
			for x in range(SIZE.x):
				var gap: float = absf(tool.buffer.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF) - server.get_voxel_f(x, y, z, VoxelBuffer.CHANNEL_SDF))

				if gap > worst:
					worst = gap
					at = Vector3i(x, y, z)

	return [worst, at]


func _initialize() -> void:
	# The edits, oldest first: a pit dug with the shovel (1.5 m spheres) across the 32 m line, then a garden levelled over it with the hoe's
	# 2.5 m fill and cut spheres (server_items _level_ground: a fill's top, a cut's bottom, at the garden's height).
	var edits: Array = []   # [fill: bool, centre, radius]

	for n in range(8):
		edits.append([false, Vector3(27.0 + n * 1.2, GROUND_Y + 0.5, 30.0 + float(n % 3)), 1.5])
		edits.append([false, Vector3(27.5 + n * 1.2, GROUND_Y - 0.6, 31.0), 1.5])

	for x in range(26, 38, 1):
		for z in [29.5, 30.5, 31.5]:
			edits.append([true, Vector3(float(x) + 0.5, GROUND_Y + 0.2 - 2.5, z), 2.5])

	edits.append([false, Vector3(33.5, GROUND_Y + 0.2 + 2.5 - 0.3, 30.5), 2.5])

	var server: VoxelBuffer = _ground()
	var a = _client(func(_b): return true)
	var b = _client(func(blk: Vector3i): return blk.x < 2)   # stands to the west: the ground east of x 32 is not loaded at full detail
	var c = null
	var parts: Dictionary = {Apply.WHOLE: 0, Apply.PART: 0, Apply.NONE: 0}

	for n in range(edits.size()):
		var e: Array = edits[n]
		GroundOps.apply_op(server, Vector3.ZERO, GroundOps.KIND_FILL if e[0] else GroundOps.KIND_DIG, 0, e[1], e[2])
		Apply.apply(a, e[1], e[2], e[0])
		parts[Apply.apply(b, e[1], e[2], e[0])] += 1

		if c != null:
			Apply.apply(c, e[1], e[2], e[0])

		if n == floori(edits.size() * 0.5):
			c = _client(func(blk: Vector3i): return blk.x >= 2 or blk.z >= 2, server)   # joins now: its loaded blocks come from the server as they are

	_load_rest(b, server)
	_load_rest(c, server)
	var wa: Array = _worst(a, server)
	var wb: Array = _worst(b, server)
	var wc: Array = _worst(c, server)
	check(int(parts[Apply.PART]) > 10, "the far player had %d edits only partly on its loaded ground (%d whole, %d none)" % [parts[Apply.PART], parts[Apply.WHOLE], parts[Apply.NONE]])
	check(float(wa[0]) < 1.0e-4, "the player with all the ground loaded holds the server's ground (worst %.5f at %s)" % [wa[0], str(wa[1])])
	check(float(wb[0]) < 1.0e-4, "the player standing off holds the server's ground once its far blocks come (worst %.5f at %s)" % [wb[0], str(wb[1])])
	check(float(wc[0]) < 1.0e-4, "the player who joined halfway holds the server's ground too (worst %.5f at %s)" % [wc[0], str(wc[1])])
	var top: float = NAN

	for y in range(SIZE.y - 1, -1, -1):
		if b.buffer.get_voxel_f(30, y, 31, VoxelBuffer.CHANNEL_SDF) <= 0.0:
			top = float(y)
			break

	check(top >= GROUND_Y - 1.0, "no pit on the far player's side of the garden (ground top %.0f m, the garden %.0f m)" % [top, GROUND_Y])

	# 2. The stream: answers asked for before an edit there.
	var stream = StreamScript.new()
	var waiting: Vector4i = Vector4i(1, 1, 1, 0)
	var spare: Vector4i = Vector4i(2, 1, 1, 0)
	var taken: Vector4i = Vector4i(3, 1, 1, 0)
	var after: Vector4i = Vector4i(4, 1, 1, 0)
	stream._waiting[waiting] = true
	stream._asked[waiting] = true
	stream._asked[spare] = true            # a prefetch still on its way
	stream._waiting[taken] = true
	stream._asked[taken] = true
	stream._answers[taken] = PackedByteArray([1, 2, 3])   # answered, not yet picked up by its loader
	stream.take_requests()
	stream.forget_blocks([waiting, spare, taken])
	check(not stream._answers.has(taken), "an answer waiting for its loader when the edit came is not used")
	stream.deliver(PackedInt32Array([waiting.x, waiting.y, waiting.z, waiting.w, spare.x, spare.y, spare.z, spare.w]), [PackedByteArray([4]), PackedByteArray([5])])
	check(not stream._answers.has(waiting) and not stream._spare.has(spare) and stream.outdated_dropped == 2, "answers asked for before the edit and arriving after it are dropped (%d)" % stream.outdated_dropped)
	var again: Array = stream.take_requests()
	var keys: PackedInt32Array = again[0]
	var asked: Array = []

	for k in range(0, keys.size(), 4):
		asked.append(Vector4i(keys[k], keys[k + 1], keys[k + 2], keys[k + 3]))

	check(asked.has(waiting) and asked.has(taken) and int(again[1]) == 2, "the blocks their loaders wait for are asked for again (%s)" % str(asked))
	check(not stream._asked.has(spare), "the dropped prefetch is forgotten, so it is asked for again when needed")
	stream.deliver(PackedInt32Array([waiting.x, waiting.y, waiting.z, waiting.w]), [PackedByteArray([6])])
	check(stream._answers.get(waiting, PackedByteArray()) == PackedByteArray([6]), "the answer to the new request reaches the loader")
	stream._waiting[after] = true
	stream.deliver(PackedInt32Array([after.x, after.y, after.z, after.w]), [PackedByteArray([7])])
	check(stream._answers.has(after), "a block no edit touched is answered as before")

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)

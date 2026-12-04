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
# 3. A dig made while none of its ground is loaded here is redrawn once that ground loads (#2199: a player who walked back after a friend dug
#    stood on the ground from before the dig, though the data held the hole).
#   godot --headless --path . --script res://src/worldgen/tools/test_ground_edit_sync.gd

const Apply := preload("res://src/client/ground_edit_apply.gd")
const StreamScript := preload("res://src/stream/network_voxel_stream.gd")

const SIZE := Vector3i(64, 48, 64)
const GROUND_Y := 20.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


# A ground of 16 m blocks (as the server and Voxel Tools keep it), each a VoxelBuffer, with the server's own edit rule applied block by block
# (ground_ops.gd apply_op works on one block at its origin, as the server's store does).
class Ground:
	extends RefCounted
	const LIMIT := Vector3i(4, 3, 4)   # blocks: 64 x 48 x 64 m
	const Ops := preload("res://src/stream/ground_ops.gd")
	var blocks: Dictionary = {}   # Vector3i -> VoxelBuffer

	func _init(ground_y: float) -> void:
		for bz in range(LIMIT.z):
			for by in range(LIMIT.y):
				for bx in range(LIMIT.x):
					var buffer: VoxelBuffer = VoxelBuffer.new()
					buffer.create(16, 16, 16)
					buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)

					for z in range(16):
						for y in range(16):
							for x in range(16):
								buffer.set_voxel_f(float(by * 16 + y) - ground_y, x, y, z, VoxelBuffer.CHANNEL_SDF)   # above 0 is air, as the server's

					blocks[Vector3i(bx, by, bz)] = buffer

	func edit(fill: bool, center: Vector3, radius: float) -> void:
		var reach: float = radius + 2.0
		var lo: Vector3i = Vector3i(((center - Vector3.ONE * reach) / 16.0).floor())
		var hi: Vector3i = Vector3i(((center + Vector3.ONE * reach) / 16.0).floor())

		for bz in range(lo.z, hi.z + 1):
			for by in range(lo.y, hi.y + 1):
				for bx in range(lo.x, hi.x + 1):
					var block: Vector3i = Vector3i(bx, by, bz)

					if blocks.has(block):
						Ops.apply_op(blocks[block], Vector3(block * 16), Ops.KIND_FILL if fill else Ops.KIND_DIG, 0, center, radius)

	func get_f(at: Vector3i) -> float:
		var block: Vector3i = Vector3i((Vector3(at) / 16.0).floor())
		var local: Vector3i = at - block * 16
		return (blocks[block] as VoxelBuffer).get_voxel_f(local.x, local.y, local.z, VoxelBuffer.CHANNEL_SDF)

	func set_f(at: Vector3i, v: float) -> void:
		var block: Vector3i = Vector3i((Vector3(at) / 16.0).floor())
		var local: Vector3i = at - block * 16
		(blocks[block] as VoxelBuffer).set_voxel_f(v, local.x, local.y, local.z, VoxelBuffer.CHANNEL_SDF)


# A client's terrain: its own Ground with only some blocks loaded at full detail. Its do_sphere is the server's rule: the real Voxel Tools sphere
# edit gave the server's ground for an edit wholly on loaded ground (Dave's own view matched the server).
class FakeTool:
	extends RefCounted
	const LIMIT := Vector3i(64, 48, 64)
	var ground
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
		return ground.get_f(at)

	var writes: int = 0

	func set_voxel_f(at: Vector3i, v: float) -> void:
		assert(bool(loaded.call(Vector3i((Vector3(at) / 16.0).floor()))), "an edit wrote ground that is not loaded")
		ground.set_f(at, v)
		writes += 1

	func do_sphere(center: Vector3, radius: float) -> void:
		ground.edit(mode == VoxelTool.MODE_ADD, center, radius)


func _client(loaded: Callable, from = null) -> FakeTool:
	var tool = FakeTool.new()
	tool.ground = Ground.new(GROUND_Y)
	tool.loaded = loaded

	if from != null:
		for block in from.blocks:
			tool.ground.blocks[block].copy_channel_from(from.blocks[block], VoxelBuffer.CHANNEL_SDF)

	return tool


# The blocks a client had not loaded come from the server with every edit in them.
func _load_rest(tool, server) -> void:
	for block in server.blocks:
		if not bool(tool.loaded.call(block)):
			tool.ground.blocks[block].copy_channel_from(server.blocks[block], VoxelBuffer.CHANNEL_SDF)


# The voxels within `reach` of `center` (what a redraw writes).
func _within(center: Vector3, reach: float) -> int:
	var n: int = 0
	var lo: Vector3i = Vector3i((center - Vector3.ONE * reach).floor())
	var hi: Vector3i = Vector3i((center + Vector3.ONE * reach).ceil())

	for z in range(lo.z, hi.z + 1):
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				if Vector3(x, y, z).distance_to(center) <= reach:
					n += 1

	return n


# The largest difference from the server's ground, and where.
func _worst(tool, server) -> Array:
	var worst: float = 0.0
	var at: Vector3i = Vector3i.ZERO

	for z in range(SIZE.z):
		for y in range(SIZE.y):
			for x in range(SIZE.x):
				var gap: float = absf(tool.ground.get_f(Vector3i(x, y, z)) - server.get_f(Vector3i(x, y, z)))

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

	var server = Ground.new(GROUND_Y)
	var a = _client(func(_b): return true)
	var b = _client(func(blk: Vector3i): return blk.x < 2)   # stands to the west: the ground east of x 32 is not loaded at full detail
	var c = null
	var parts: Dictionary = {Apply.WHOLE: 0, Apply.PART: 0, Apply.NONE: 0}

	for n in range(edits.size()):
		var e: Array = edits[n]
		server.edit(e[0], e[1], e[2])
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
		if b.ground.get_f(Vector3i(30, y, 31)) <= 0.0:
			top = float(y)
			break

	check(top >= GROUND_Y - 1.0, "no pit on the far player's side of the garden (ground top %.0f m, the garden %.0f m)" % [top, GROUND_Y])

	# 2. The stream: answers asked for before an edit there.
	var stream = StreamScript.new()
	var waiting: Vector4i = Vector4i(1, 1, 1, 0)
	var spare: Vector4i = Vector4i(2, 1, 1, 0)
	var taken: Vector4i = Vector4i(3, 1, 1, 0)
	var after: Vector4i = Vector4i(4, 1, 1, 0)
	for key in [waiting, taken]:   # two loaders waiting, their requests sent
		stream._waiting[key] = true
		stream._asked[key] = true
		stream._outbox.append_array(PackedInt32Array([key.x, key.y, key.z, key.w]))

	stream._asked[spare] = true   # a prefetch sent with them
	stream._prefetch.append_array(PackedInt32Array([spare.x, spare.y, spare.z, spare.w]))
	stream.take_requests()
	stream.deliver(PackedInt32Array([taken.x, taken.y, taken.z, taken.w]), [PackedByteArray([1, 2, 3])])   # answered, not yet picked up by its loader
	var queued: Vector4i = Vector4i(5, 1, 1, 0)   # a loader whose request was still queued when the edit came: asked after it, so its answer is good
	stream._waiting[queued] = true
	stream._asked[queued] = true
	stream._outbox.append_array(PackedInt32Array([queued.x, queued.y, queued.z, queued.w]))
	stream.forget_blocks([waiting, spare, taken, queued])
	check(not stream._answers.has(taken), "an answer waiting for its loader when the edit came is not used")
	stream.deliver(PackedInt32Array([waiting.x, waiting.y, waiting.z, waiting.w, spare.x, spare.y, spare.z, spare.w]), [PackedByteArray([4]), PackedByteArray([5])])
	check(not stream._answers.has(waiting) and not stream._spare.has(spare) and stream.outdated_dropped == 2, "answers asked for before the edit and arriving after it are dropped (%d)" % stream.outdated_dropped)
	var again: Array = stream.take_requests()
	var keys: PackedInt32Array = again[0]
	var asked: Array = []

	for k in range(0, keys.size(), 4):
		asked.append(Vector4i(keys[k], keys[k + 1], keys[k + 2], keys[k + 3]))

	check(asked.has(waiting) and asked.has(taken) and asked.has(queued) and int(again[1]) == 3, "the blocks their loaders wait for are asked for again, the queued one once (%s)" % str(asked))
	stream.deliver(PackedInt32Array([queued.x, queued.y, queued.z, queued.w]), [PackedByteArray([8])])
	check(stream._answers.has(queued), "the queued request's answer, asked after the edit, is used")
	check(not stream._asked.has(spare), "the dropped prefetch is forgotten, so it is asked for again when needed")
	stream.deliver(PackedInt32Array([waiting.x, waiting.y, waiting.z, waiting.w]), [PackedByteArray([6])])
	check(stream._answers.get(waiting, PackedByteArray()) == PackedByteArray([6]), "the answer to the new request reaches the loader")
	stream._waiting[after] = true
	stream.deliver(PackedInt32Array([after.x, after.y, after.z, after.w]), [PackedByteArray([7])])
	check(stream._answers.has(after), "a block no edit touched is answered as before")

	# 3. A late arrival (#2199, 3 Dec 2026): the dig came while none of its ground was loaded here; the ground then loads from the server with the
	# hole in it, and the edit is redrawn there (written back unchanged, so Voxel Tools draws it and its coarser levels again).
	var late_server = Ground.new(GROUND_Y)
	var away: Dictionary = {"loaded": false}
	var late = _client(func(_b): return bool(away["loaded"]))
	var pending: Array = []
	var hole: Vector3 = Vector3(40.0, GROUND_Y, 40.0)

	for depth in [0.0, 0.75, 1.5]:
		late_server.edit(false, hole - Vector3(0.0, depth, 0.0), 0.9)

		if Apply.apply(late, hole - Vector3(0.0, depth, 0.0), 0.9, false) == Apply.NONE:
			Apply.note_skipped(pending, hole - Vector3(0.0, depth, 0.0), 0.9)

	check(pending.size() == 3 and late.writes == 0, "the three digs made while away are kept to redraw (%d), nothing written yet" % pending.size())
	check(Apply.redraw_loaded(late, pending) == 0 and pending.size() == 3, "nothing is redrawn while that ground is still not loaded")
	away["loaded"] = true

	for block in late_server.blocks:   # walked back: the blocks come from the server with the hole
		late.ground.blocks[block].copy_channel_from(late_server.blocks[block], VoxelBuffer.CHANNEL_SDF)

	var reach_voxels: int = 0

	for depth in [0.0, 0.75, 1.5]:
		reach_voxels += _within(hole - Vector3(0.0, depth, 0.0), 0.9 + Apply.BAND_M)

	var first: int = Apply.redraw_loaded(late, pending, 0)   # no time to spare: one edit per call
	check(first == 1 and pending.size() == 2, "with no time to spare one edit is redrawn per call (%d), the rest wait (%d)" % [first, pending.size()])
	var redrawn: int = first + Apply.redraw_loaded(late, pending, 1000000)
	var wl: Array = _worst(late, late_server)
	check(redrawn == 3 and pending.is_empty() and late.writes == reach_voxels, "once loaded, all three are redrawn (%d), every voxel within their reach written once each (%d of %d) and none is left" % [redrawn, late.writes, reach_voxels])
	check(float(wl[0]) < 1.0e-6, "the redraw changes nothing: the late player's ground is the server's, hole and all (worst %.6f)" % wl[0])
	var half: Dictionary = {"west": true}
	var partly = _client(func(blk: Vector3i): return blk.x < 2 or not bool(half["west"]))
	var edge: Array = []
	Apply.note_skipped(edge, Vector3(32.0, GROUND_Y, 20.0), 0.9)   # across the 32 m line: only its west half loaded
	check(Apply.redraw_loaded(partly, edge) == 0 and edge.size() == 1 and partly.writes == 0, "an edit only partly on loaded ground waits, nothing written")
	half["west"] = false
	check(Apply.redraw_loaded(partly, edge) == 1 and edge.is_empty(), "and is redrawn once the rest of its ground loads")
	var many: Array = []

	for n in range(Apply.PENDING_MOST + 5):
		Apply.note_skipped(many, Vector3(float(n), 0.0, 0.0), 1.0)

	check(many.size() == Apply.PENDING_MOST and is_equal_approx((many[0][0] as Vector3).x, 5.0), "at most %d are kept, the oldest dropped" % Apply.PENDING_MOST)

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)

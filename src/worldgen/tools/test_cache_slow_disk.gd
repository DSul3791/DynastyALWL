extends SceneTree

# The client ground cache never writes to disk on the ground workers (Dave 6 Dec 2026, his son on a hard drive "keeps running out of
# ground"): Voxel Tools' SQLite stream writes to disk inside save_voxel_block about every 64 blocks, so on a slow disk the ground
# workers waited in turns and the ground built slower than the player moved. save_block keeps a copy (served by load_block) and
# flush, on the cache task's worker, hands the copies to the tile files.
#   godot --headless --path . --script res://src/worldgen/tools/test_cache_slow_disk.gd      Prints "Test done: N pass, N fail".

const CacheScript := preload("res://src/stream/client_block_cache.gd")
const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const WORLD := {"tile_size_m": 15360.0, "min_tile": -10, "tiles_per_side": 21}
const SIZE := 16

var passes: int = 0
var failures: int = 0
var _threaded_cache = null


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("ok   ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _fresh_cache(name: String):
	var dir: String = "user://test_cache_slow_disk_%s" % name
	DirAccess.make_dir_recursive_absolute(dir)

	for sub in DirAccess.get_directories_at(dir):
		for file in DirAccess.get_files_at(dir + "/" + sub):
			DirAccess.remove_absolute(dir + "/" + sub + "/" + file)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var cache = CacheScript.new()
	cache.setup(dir, WORLD, {}, 64)
	return cache


func _block(sdf: float) -> VoxelBuffer:
	var buffer: VoxelBuffer = Layout.make_buffer(SIZE)
	buffer.fill_f(sdf, Layout.CHANNEL_SDF)
	return buffer


func _read(cache, block: Vector3i) -> float:
	var buffer: VoxelBuffer = Layout.make_buffer(SIZE)

	if not cache.load_block(buffer, block, 0):
		return NAN

	return buffer.get_voxel_f(8, 8, 8, Layout.CHANNEL_SDF)


func _save_some(index: int) -> void:
	_threaded_cache.save_block(_block(10.0 + float(index % 7)), Vector3i(index, 3, 0), 0)


func _init() -> void:
	# 1. A save touches no file: the block waits in memory and is served from there.
	var cache = _fresh_cache("one")
	cache.save_block(_block(40.0), Vector3i(1, 2, 3), 0)
	check(cache._streams.is_empty(), "a save opens no tile file on the ground worker")
	check(cache.pending_count() == 1, "the block waits to be written (%d)" % cache.pending_count())
	check(absf(_read(cache, Vector3i(1, 2, 3)) - 40.0) < 0.1, "and is served before it is written")

	# 2. The flush writes it; it is still served, now from the file, and the wait list is empty.
	cache.flush()
	check(cache.pending_count() == 0, "the flush empties the wait list")
	check(not cache._streams.is_empty(), "the flush opened the tile file")
	check(absf(_read(cache, Vector3i(1, 2, 3)) - 40.0) < 0.1, "the block comes back from the file after the flush")

	# 3. A newer save replaces the waiting copy; a buffer saved is left intact for the mesher.
	var mesh_me: VoxelBuffer = _block(20.0)
	cache.save_block(mesh_me, Vector3i(1, 2, 3), 0)
	cache.save_block(mesh_me, Vector3i(1, 2, 3), 0)
	check(absf(mesh_me.get_voxel_f(8, 8, 8, Layout.CHANNEL_SDF) - 20.0) < 0.1, "a buffer saved twice stays intact")
	check(absf(_read(cache, Vector3i(1, 2, 3)) - 20.0) < 0.1, "the newer copy is served")
	cache.flush()
	check(absf(_read(cache, Vector3i(1, 2, 3)) - 20.0) < 0.1, "and written over the old one")

	# 4. An edit outdates a waiting block: it is not served (asked of the server again).
	cache.save_block(_block(30.0), Vector3i(5, 0, 5), 0)
	cache.forget_area(Vector3(5 * SIZE + 8, 8, 5 * SIZE + 8), 2.0)
	check(is_nan(_read(cache, Vector3i(5, 0, 5))), "a waiting block an edit outdated is not served")
	cache.save_block(_block(31.0), Vector3i(5, 0, 5), 0)
	check(absf(_read(cache, Vector3i(5, 0, 5)) - 31.0) < 0.1, "the server's copy after the edit is served")

	# 5. A held tile (waiting for its catch-up) is neither saved nor served.
	cache.save_block(_block(49.0), Vector3i(2, 2, 2), 0)
	cache._held["0,0"] = true
	check(is_nan(_read(cache, Vector3i(2, 2, 2))), "a held tile's waiting block is not served")
	cache.save_block(_block(50.0), Vector3i(2, 3, 2), 0)
	cache._held.erase("0,0")
	check(is_nan(_read(cache, Vector3i(2, 3, 2))), "a block saved while its tile was held is not kept")
	cache._held["0,0"] = true
	cache._held.erase("0,0")

	# 6. Clearing the cache (ground reload) drops the waiting blocks.
	cache.save_block(_block(60.0), Vector3i(7, 1, 7), 0)
	cache.clear_all()
	check(cache.pending_count() == 0, "clear_all drops the waiting blocks")
	check(is_nan(_read(cache, Vector3i(7, 1, 7))), "and a dropped block is not served")

	# 7. Memory stays bounded: past PENDING_MAX the old way (the worker saves itself), every block still served.
	var many = _fresh_cache("many")
	var count: int = CacheScript.PENDING_MAX + 40

	for n in range(count):
		many.save_block(_block(1.0 + float(n % 5)), Vector3i(n, 1, 0), 0)

	check(many.pending_count() == CacheScript.PENDING_MAX, "the wait list stops at %d (%d)" % [CacheScript.PENDING_MAX, many.pending_count()])
	check(many.needs_drain(), "a backlog asks for an early flush")
	var missing: int = 0

	for n in range(count):
		if absf(_read(many, Vector3i(n, 1, 0)) - (1.0 + float(n % 5))) > 0.1:
			missing += 1

	check(missing == 0, "every block saved is served (%d missing)" % missing)
	many.flush()
	missing = 0

	for n in range(count):
		if absf(_read(many, Vector3i(n, 1, 0)) - (1.0 + float(n % 5))) > 0.1:
			missing += 1

	check(many.pending_count() == 0 and missing == 0, "after the flush, all from the files (%d waiting, %d missing)" % [many.pending_count(), missing])

	# 8. Saves on many threads while a flush runs on another: nothing lost, nothing left waiting after a last flush.
	_threaded_cache = _fresh_cache("threads")
	var saves: int = WorkerThreadPool.add_group_task(_save_some, 600, 4)
	var flushes: int = WorkerThreadPool.add_task(_threaded_cache.flush)
	WorkerThreadPool.wait_for_group_task_completion(saves)
	WorkerThreadPool.wait_for_task_completion(flushes)
	_threaded_cache.flush()
	missing = 0

	for n in range(600):
		if absf(_read(_threaded_cache, Vector3i(n, 3, 0)) - (10.0 + float(n % 7))) > 0.1:
			missing += 1

	check(_threaded_cache.pending_count() == 0 and missing == 0, "saves during a flush on another thread all land (%d missing)" % missing)

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

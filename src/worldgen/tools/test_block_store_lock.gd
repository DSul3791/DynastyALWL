extends SceneTree

# The generated-ground cache under load from many threads (robot play test 23 Nov 2026: "ERROR: database is locked" twice at load_block while
# the workers built ground). Five threads do what the workers and idle builders do: look a block up, make and save it when it is missing, read
# old ones again, while the SQLite stream writes its cached blocks out. Through the block store's _cache_load and _cache_save every read either
# finds its block or reports it missing (no read fails, no saved block comes back wrong) and no read waits long. The settled copies (ground
# settle) take their own lock round every SQLite call.
#   godot --headless --path . --script res://src/worldgen/tools/test_block_store_lock.gd

const BlockStore := preload("res://src/stream/server_block_store.gd")
const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const THREADS := 5
const PER_THREAD := 6000
const WAIT_OVER_US := 100000   # a call waits for the other threads' holds at most, plus this (without the lock a read beside a write-out waited about a second, then failed)

var failures: int = 0
var store
var stream: VoxelStreamSQLite
var counts: Array = [0, 0, 0]
var wrong: int = 0
var worst_us: int = 0
var worst_wait_us: int = 0   # the longest time a read or save waited for the lock
var worst_hold_us: int = 0   # the longest time one call held the lock (a save that wrote the stream's cached blocks out, or a slow read: the disk's time)
var next_key: int = 0
var saved: Dictionary = {}   # every key saved
var m: Mutex = Mutex.new()


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func key_of(k: int) -> Vector3i:
	@warning_ignore("integer_division")
	return Vector3i(k % 300, 0, k / 300)


# Runs `call` (a _cache_load or _cache_save) with the store's lock taken first, so the wait for the lock and the time it is held are apart.
# The lock is recursive: the call takes it again inside at once. Returns [waited us, held us, the call's result].
func locked(call: Callable) -> Array:
	var t0: int = Time.get_ticks_usec()
	store._cache_db_mutex.lock()
	var t1: int = Time.get_ticks_usec()
	var result: int = call.call()
	var t2: int = Time.get_ticks_usec()
	store._cache_db_mutex.unlock()
	return [t1 - t0, t2 - t1, result]


func worker() -> void:
	var buf: VoxelBuffer = Layout.make_buffer(16)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(OS.get_thread_caller_id())

	for i in PER_THREAD:
		m.lock()
		var k: int = next_key
		next_key += 1
		m.unlock()
		var key: Vector3i = key_of(k) if rng.randf() < 0.7 else key_of(rng.randi_range(0, maxi(k - THREADS * 4, 0)))
		var t0: int = Time.get_ticks_usec()
		var times: Array = locked(func() -> int: return store._cache_load(stream, buf, key, 0))
		var r: int = times[2]
		m.lock()
		counts[r] += 1
		worst_us = maxi(worst_us, times[0] + times[1])
		worst_wait_us = maxi(worst_wait_us, times[0])
		worst_hold_us = maxi(worst_hold_us, times[1])

		if r == VoxelStream.RESULT_BLOCK_FOUND and buf.get_voxel(1, 1, 1, Layout.CHANNEL_ROCK) != key.x % 200 + 1:
			wrong += 1

		m.unlock()

		if r != VoxelStream.RESULT_BLOCK_FOUND:
			buf.fill(key.x % 200 + 1, Layout.CHANNEL_ROCK)
			var copy: VoxelBuffer = BlockStore.copy_of(buf)
			var saving: Array = locked(func() -> int:
				store._cache_save(stream, copy, key, 0)
				return 0
			)
			m.lock()
			saved[key] = true
			worst_wait_us = maxi(worst_wait_us, saving[0])
			worst_hold_us = maxi(worst_hold_us, saving[1])
			m.unlock()


func _init() -> void:
	var path: String = ProjectSettings.globalize_path("user://test_block_store_lock.sqlite")
	DirAccess.remove_absolute(path)
	store = BlockStore.new()
	stream = VoxelStreamSQLite.new()
	stream.database_path = path
	store._warm(stream)
	var threads: Array = []
	var t_start: int = Time.get_ticks_msec()

	for n in THREADS:
		var t := Thread.new()
		t.start(worker)
		threads.append(t)

	for t in threads:
		t.wait_to_finish()

	var took: int = Time.get_ticks_msec() - t_start
	print("  %d reads in %d ms: %d failed, %d missing, %d found; longest read %d us; longest wait for the lock %d us, longest hold %d us" % [THREADS * PER_THREAD, took, counts[0], counts[1], counts[2], worst_us, worst_wait_us, worst_hold_us])
	check(counts[0] == 0, "no read of the generated-ground cache fails while other threads save (%d failed)" % counts[0])
	check(wrong == 0 and counts[2] > 0, "every block read back is the one saved (%d wrong of %d)" % [wrong, counts[2]])
	# A call waits only while the other threads hold the lock. A hold is the disk's time (Lane A, 19 Dec 2026: a read waited 849 ms beside a
	# write-out; in another round a read took 185 ms while no save took over 7 ms), so the wait is measured against the longest hold, not a
	# fixed time (never under the old 300 ms). Workers wait; the server frame never waits (checked below).
	check(worst_wait_us < maxi(300000, THREADS * worst_hold_us + WAIT_OVER_US), "no call waits longer than the other threads' holds (wait %d us, longest hold %d us)" % [worst_wait_us, worst_hold_us])

	# After a flush taken under the same lock, every block saved is in the file.
	store._cache_db_mutex.lock()
	stream.flush()
	store._cache_db_mutex.unlock()
	var again: VoxelStreamSQLite = VoxelStreamSQLite.new()
	again.database_path = path
	var buf: VoxelBuffer = Layout.make_buffer(16)
	var missing: int = 0

	for key in saved:
		if again.load_voxel_block(buf, key, 0) != VoxelStream.RESULT_BLOCK_FOUND or buf.get_voxel(1, 1, 1, Layout.CHANNEL_ROCK) != key.x % 200 + 1:
			missing += 1

	check(saved.size() > 10000 and missing == 0, "after the flush, every one of the %d saved blocks is in the file, as saved (%d missing)" % [saved.size(), missing])

	# The server frame never waits for the lock: while a worker holds it, a frame read finds nothing at once (the block is made again).
	var holder := Thread.new()
	holder.start(func() -> void:
		store._cache_db_mutex.lock()
		OS.delay_msec(400)
		store._cache_db_mutex.unlock()
	)
	OS.delay_msec(100)
	var f0: int = Time.get_ticks_usec()
	var frame_read: int = store._cache_load(stream, buf, saved.keys()[0], 0)
	var frame_us: int = Time.get_ticks_usec() - f0
	holder.wait_to_finish()
	check(frame_read == VoxelStream.RESULT_BLOCK_NOT_FOUND and frame_us < 50000, "a frame read while the lock is held does not wait (%d us, result %d)" % [frame_us, frame_read])
	check(store._cache_load(stream, buf, saved.keys()[0], 0) == VoxelStream.RESULT_BLOCK_FOUND, "a frame read with the lock free finds the block")

	# Every SQLite call of the block store's cache and of the settled copies goes through its lock.
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_block_store.gd")
	var settle_src: String = FileAccess.get_file_as_string("res://src/stream/ground_settle.gd")
	check(src.count("cache.load_voxel_block(") == 1 and src.count("cache.save_voxel_block(") == 1 and not src.contains("_cache_now().load_voxel_block(") and not src.contains("stream.load_voxel_block("), "the block store reads and writes its cache only through _cache_load and _cache_save")
	check(settle_src.count("_db.load_voxel_block(") == 2 and settle_src.count("_db_mutex.lock()") == 2, "the settled copies read and write their file under their own lock")
	print("block store lock: %d failures" % failures)
	quit(1 if failures > 0 else 0)

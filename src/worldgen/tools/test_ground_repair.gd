extends SceneTree

# Dave 6 Dec 2026 (TINY on 12155): "his ground disappeared and he got a message saying the ground would come back when it loads but its not
# coming back. even when we run back to our camp." A block the server does not answer in time fails for good and the engine keeps it as empty
# air until it leaves the view. In play the client now asks again: a new stream once it is quiet after a failure (GroundWatchdog.repair_due,
# terrain_client._repair_ground), and waiting for ground never gives up for good (terrain_client._run_ground_watchdog).
# Pins: the stream notes when a block failed for good; repair_due waits for quiet, for nothing outstanding and between repairs.
#   godot --headless --path . --script res://src/worldgen/tools/test_ground_repair.gd

const StreamScript := preload("res://src/stream/network_voxel_stream.gd")
const Watchdog := preload("res://src/client/ground_watchdog.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	# 1. A block nobody answers fails for good and the stream says when.
	var stream = StreamScript.new()
	stream.timeout_msec = 200
	check(stream.last_fail_msec < 0, "a new stream has had no failure")
	var result: Array = [-1]
	var thread: Thread = Thread.new()
	var before: int = Time.get_ticks_msec()
	thread.start(func():
		var buffer: VoxelBuffer = VoxelBuffer.new()
		buffer.create(16, 16, 16)
		result[0] = stream._load(buffer, Vector3i(5, 0, 5), 0))
	thread.wait_to_finish()
	check(int(result[0]) == VoxelStream.RESULT_ERROR and stream.timeouts == 1, "an unanswered block fails (result %d, timeouts %d)" % [int(result[0]), stream.timeouts])
	check(stream.last_fail_msec >= before and stream.failed_total() == 1 and stream.pending() == 0, "the stream notes when it failed (%d ms after the start), nothing left outstanding" % (stream.last_fail_msec - before))
	stream.close()

	# 2. When the in-play repair runs.
	var quiet: int = int(Watchdog.REPAIR_QUIET_S * 1000.0)
	var every: int = int(Watchdog.REPAIR_EVERY_S * 1000.0)
	var fail_at: int = 100000
	check(not Watchdog.repair_due(fail_at + quiet - 1, 0, fail_at, -1), "not before the stream has been quiet REPAIR_QUIET_S after the failure")
	check(Watchdog.repair_due(fail_at + quiet, 0, fail_at, -1), "after it: a repair (a new stream, the engine asks again for the empty block)")
	check(not Watchdog.repair_due(fail_at + quiet, 3, fail_at, -1), "not while blocks are outstanding (a restart would leave them empty too)")
	check(not Watchdog.repair_due(fail_at + quiet, 0, -1, -1), "no block of this stream failed for good (every new stream starts with none): nothing")
	check(not Watchdog.repair_due(fail_at + quiet, 0, fail_at, fail_at + quiet - 1000), "not again within REPAIR_EVERY_S of the last repair")
	check(Watchdog.repair_due(fail_at + quiet + every, 0, fail_at, fail_at), "a failure on the new stream after that: repaired again")

	# 3. In play the watchdog never restarts with blocks outstanding, and a repair counts as its try.
	var dog = Watchdog.new()
	var failed_now: int = 3
	var t: int = 1000
	dog.step(t, true, 2, 10, failed_now, true)
	var acted: String = ""

	for _k in 200:   # 20 s waiting, blocks outstanding, no block arriving
		t += 100
		acted = dog.step(t, true, 2, 10, failed_now, true)

		if acted != "":
			break

	check(acted == "", "in play with blocks outstanding: no retry (it would leave them empty), got '%s'" % acted)
	var dog2 = Watchdog.new()
	dog2.note_restart(50000, failed_now)
	var early: String = ""

	for k in 150:   # 15 s after a repair, waiting while the view is rebuilt, nothing outstanding
		early = dog2.step(50000 + 100 * (k + 1), true, 0, 0, failed_now, true)

		if early != "":
			break

	check(early == "", "15 s after a repair the rebuild is not taken for a new failure (got '%s')" % early)

	print("test_ground_repair: %d failures" % failures)
	quit(1 if failures > 0 else 0)

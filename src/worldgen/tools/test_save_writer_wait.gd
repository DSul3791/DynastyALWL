extends SceneTree

# A timer or goal save never holds the tick for the last save's background writer (Lane A soak 1 Dec 2026: goal completions asked for a save
# every second or two at 64 players, and each such save waited in _finish_writer for the write before: 274 ms a save, worst 1.4 s).
# Here the writer is held busy, a goal completion asks for the next tick's save, and: the tick returns at once without saving; the save
# is still owed and runs on the first tick the writer is idle; a change made after that save is not in it; and after a restart the
# changed player and an unchanged one read back as saved.
#   godot --headless --path . --script res://src/worldgen/tools/test_save_writer_wait.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

const DIR := "user://test_save_writer_wait"
const RELEASE_AFTER_MS := 3000   # a tick that still waited for the writer would end only then, having saved

var failures: int = 0
var _gate: Semaphore = Semaphore.new()


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make():
	var it = ItemsScript.new()
	it.send_full = func(_p, _b): pass
	it.send_slots = func(_p, _b): pass
	it.send_world_items = func(_p, _a, _r): pass
	it.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	it.send_notice = func(_p, _t): pass
	it.send_purse = func(_p, _c): pass
	it.ground_height = func(_x, _z): return 10.0
	it.setup(ItemTableScript.load_default(), DIR)
	return it


func _held_write() -> void:
	_gate.wait()


func _release_later() -> void:
	OS.delay_msec(RELEASE_AFTER_MS)
	_gate.post()


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = make()
	items.peer_connected_hello(1, "writer-wait-changed")
	items.peer_connected_hello(2, "writer-wait-unchanged")
	items.add_coins(2, 3, "goal")
	items._dirty = true
	items.save()
	items._finish_writer()
	var coins_1: int = items.coins_of(1)
	var coins_2: int = items.coins_of(2)

	# The last save's writer is still busy when a goal completes.
	items._writer = Thread.new()
	items._writer.start(_held_write)
	var releaser: Thread = Thread.new()
	releaser.start(_release_later)   # so a tick that waits fails slowly instead of hanging the run
	items.add_coins(1, 7, "goal")
	items._dirty = true
	items._save_in = 0.0   # as a goal completion (GA-55)
	var saves: int = items.autosaves
	var t0: int = Time.get_ticks_usec()
	items.tick(0.05)
	var tick_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("tick with the writer busy: %.1f ms" % tick_ms)
	check(items.autosaves == saves and items._save_in <= 0.0, "no save while the writer is busy, and the save is still owed")

	releaser.wait_to_finish()

	while items._writer != null and items._writer.is_alive():
		OS.delay_msec(5)

	items.tick(0.05)
	check(items.autosaves == saves + 1 and items._save_in > 0.0, "the owed save runs on the first tick the writer is idle")

	items.add_coins(1, 5, "goal")   # after the snapshot: not in this save
	items._finish_writer()

	var after = make()   # a restart: what the files hold
	after.peer_connected_hello(1, "writer-wait-changed")
	after.peer_connected_hello(2, "writer-wait-unchanged")
	check(after.coins_of(1) == coins_1 + 7, "the changed player reads back as saved (%d, want %d)" % [after.coins_of(1), coins_1 + 7])
	check(after.coins_of(2) == coins_2, "the unchanged player reads back the same (%d, want %d)" % [after.coins_of(2), coins_2])

	if failures == 0:
		print("test_save_writer_wait: PASS")
		quit(0)
	else:
		print("test_save_writer_wait: FAIL (%d)" % failures)
		quit(1)

extends RefCounted

# DEBUG ONLY, diagnostic branch for the join hang (Dave 6 Dec 2026: "test points that write to a log file only for debug"). Every mark is one
# line written straight to user://logs/checkpoints_<pid>.log and flushed at once, from whichever thread makes it, so the last line in the file
# names the last point passed before a lock-up. Debug builds in a window only.

static var _file: FileAccess = null
static var _on: int = -1
static var _mutex: Mutex = Mutex.new()
static var _main_id: int = -1


static func on() -> bool:
	if _on < 0:
		_on = 1 if OS.is_debug_build() and DisplayServer.get_name() != "headless" else 0
		_main_id = OS.get_main_thread_id()

	return _on == 1


static func mark(what: String) -> void:
	if not on():
		return

	var who: String = "main" if OS.get_thread_caller_id() == _main_id else "thread %d" % OS.get_thread_caller_id()
	_mutex.lock()

	if _file == null:
		DirAccess.make_dir_recursive_absolute("user://logs")
		_file = FileAccess.open("user://logs/checkpoints_%d.log" % OS.get_process_id(), FileAccess.WRITE)

	if _file != null:
		_file.store_line("%d f%d %s: %s" % [Time.get_ticks_msec(), Engine.get_process_frames(), who, what])
		_file.flush()

	_mutex.unlock()


# The caller's script and line (debug builds), for marks without a name.
static func caller(depth: int = 2) -> String:
	var stack: Array = get_stack()

	if stack.size() > depth:
		return "%s:%d %s" % [str(stack[depth]["source"]).get_file(), int(stack[depth]["line"]), str(stack[depth]["function"])]

	return "?"

extends RefCounted

# QA #48 (R-CORE-FIRST-TIME, 1 Dec 2026: a first-time cost is judged against 1 s). At the welcome the world's meshes and materials go into
# the scene, Godot queues their render pipelines (and, cold, their shaders) on its worker threads, and the first frame that draws the 3D
# world waits for all of them: Lane A 6 Dec 2026, a draw of 10.6 s cold and 4.1 s warm (pipelines built: surface 79, mesh 16).
# From the welcome the main viewport draws no 3D (the Joining window covers the screen anyway); frames keep running while the workers build,
# and the world is drawn again once no pipeline has been built for QUIET_MSEC. MAX_MSEC caps the hold: whatever is left is built at the draw,
# as before. Each change of the build counts is printed, so the lane log says when the work happens and whether the first 3D frame was quick.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const QUIET_MSEC := 1000
const MIN_MSEC := 1500                  # the welcome's own queueing spreads over its next frames
const MAX_MSEC := 60000
const COUNTS := [Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION,
	Performance.PIPELINE_COMPILATIONS_DRAW]

var busy: bool = false

var _viewport: Viewport
var _started_msec: int = 0
var _changed_msec: int = 0
var _last: String = ""
var _frames: int = 0


func start(viewport: Viewport) -> void:
	if busy or viewport == null:
		return

	_viewport = viewport
	_viewport.disable_3d = true
	_started_msec = Time.get_ticks_msec()
	_changed_msec = _started_msec
	_last = counts_text()
	_frames = 0
	busy = true
	FreezeWatchScript.printer.line("Terrain client: first draw held: 3D off at the welcome; pipelines built so far %s" % _last)


# Every frame while busy; true on the frame the world is drawn again.
func step() -> bool:
	if not busy:
		return false

	_frames += 1
	var now: int = Time.get_ticks_msec()
	var text: String = counts_text()

	if text != _last:
		FreezeWatchScript.printer.line("Terrain client: first draw held %d ms, frame %d: pipelines built %s" % [now - _started_msec, _frames, text])
		_last = text
		_changed_msec = now

	if (now - _started_msec >= MIN_MSEC and now - _changed_msec >= QUIET_MSEC) or now - _started_msec >= MAX_MSEC:
		finish("quiet for %d ms" % (now - _changed_msec) if now - _started_msec < MAX_MSEC else "cap reached")
		return true

	return false


func finish(why: String) -> void:
	if not busy:
		return

	busy = false

	if is_instance_valid(_viewport):
		_viewport.disable_3d = false

	FreezeWatchScript.printer.line("Terrain client: first draw released after %d ms and %d frames (%s); pipelines built %s" % [Time.get_ticks_msec() - _started_msec, _frames, why, counts_text()])


static func counts_text() -> String:
	var parts: PackedStringArray = PackedStringArray()

	for monitor in COUNTS:
		parts.append(str(int(Performance.get_monitor(monitor))))

	return "surface %s, mesh %s, specialization %s, draw %s" % [parts[0], parts[1], parts[2], parts[3]]

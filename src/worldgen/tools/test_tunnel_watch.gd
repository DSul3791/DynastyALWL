extends SceneTree

# Tunnel watch (tech/EXCAVATION_BRACING_GROUND_DESIGN.md): a wide tunnel starts a window, the stages follow the share used, a player
# inside is told and then killed by the collapse, supports pause the timer, a narrow tunnel never warns.
#   godot --headless --path . --script res://src/worldgen/tools/test_tunnel_watch.gd

const GroundOps := preload("res://src/stream/ground_ops.gd")
const Watch := preload("res://src/stream/tunnel_watch.gd")
const Stability := preload("res://src/stream/tunnel_stability.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")

var failures: int = 0
var _radius: float = 3.2
var _collapse: bool = true


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _tunnel(_block: Vector3i) -> VoxelBuffer:
	var buffer: VoxelBuffer = Layout.make_buffer(16)

	for z in range(16):
		for y in range(16):
			for x in range(16):
				buffer.set_voxel_f(-3.0, x, y, z, Layout.CHANNEL_SDF)
				buffer.set_voxel(1, x, y, z, Layout.CHANNEL_SOIL)

	for x in range(-2, 19, 1):
		GroundOps.apply_op(buffer, Vector3.ZERO, GroundOps.KIND_DIG, 0, Vector3(float(x), 8.0, 8.0), _radius)

	return buffer


func _solid_block() -> VoxelBuffer:
	var buffer: VoxelBuffer = Layout.make_buffer(16)

	for z in range(16):
		for y in range(16):
			for x in range(16):
				buffer.set_voxel_f(-3.0, x, y, z, Layout.CHANNEL_SDF)
				buffer.set_voxel(1, x, y, z, Layout.CHANNEL_SOIL)

	return buffer


func _watch() -> Watch:
	var watch: Watch = Watch.new()
	watch.configure({"enabled": true, "collapse": _collapse})
	watch.load_block = _tunnel
	watch.surface_h = func(_x: float, _z: float) -> float: return 40.0
	return watch


func _init() -> void:
	var watch: Watch = _watch()
	watch.mark_dirty([Vector3i.ZERO])
	watch.process_dirty(0)
	var peers: Dictionary = {1: Vector3(8.0, 6.0, 8.0), 2: Vector3(500.0, 6.0, 8.0)}
	_check(watch.working_count() > 0, "a wide tunnel starts windows (%d cells)" % watch.working_count())
	peers[1] = (watch._cells.values()[0] as Dictionary)["pos"] + Vector3(1.0, 0.0, 0.0)   # inside the tunnel: the creak reaches only players within a few metres (QUAKE_NEAR_M)
	var grace: int = int(watch._cells.values()[0]["grace_ms"])
	_check(grace >= 225000 and grace <= 3600000, "grace within 225 s and 60 min (%d s)" % int(grace / 1000.0))
	var early: Dictionary = watch.tick(1000, peers)
	_check(early["quake"].is_empty() and early["collapse"].is_empty(), "quiet at the start")
	var creak: Dictionary = watch.tick(int(float(grace) * 0.7), peers)
	_check(creak["quake"].size() == 1 and int(creak["quake"][0][0]) == 1 and int(creak["quake"][0][1]) == 2, "creak (stage 2) only for the player in range")
	_near_and_warn(grace)
	var throes: Dictionary = watch.tick(int(float(grace) * 0.97), peers)
	_check(throes["quake"].size() == 1 and int(throes["quake"][0][1]) == 4 and int(throes["quake"][0][2]) > 600, "throes (stage 4), strong")
	var down: Dictionary = watch.tick(grace + 5000, peers)
	_check(down["collapse"].size() >= 1 and not (down["collapse"][0]["fills"] as Array).is_empty(), "collapse comes with rubble fills")
	_check(down["collapse"].size() >= 1 and (down["collapse"][0]["victims"] as Array).has(1) and not (down["collapse"][0]["victims"] as Array).has(2), "the player inside is a victim, the far one is not")
	_check(watch.working_count() == 0, "the failed cells are gone")

	_collapse = false
	var no_collapse: Watch = _watch()
	no_collapse.mark_dirty([Vector3i.ZERO])
	no_collapse.process_dirty(0)
	_check(no_collapse.tick(grace * 2, peers)["collapse"].is_empty() and no_collapse.working_count() > 0, "collapse switched off: the shaking goes on, nothing falls")
	_collapse = true
	var braced: Watch = _watch()
	braced.support_strength = func(_at: Vector3) -> float: return 1.0
	braced.mark_dirty([Vector3i.ZERO])
	braced.process_dirty(0)
	var late: Dictionary = braced.tick(grace * 3, peers)
	_check(late["collapse"].is_empty() and late["quake"].is_empty(), "covered by supports: no shaking and no collapse")

	# Wired as terrain_server.gd does it: the items' support list holds the tunnel up, and a changed support restarts the windows.
	var items = ItemsScript.new()
	var wired: Watch = _watch()
	wired.support_strength = items.support_strength_at
	items.support_changed = func(at: Vector3) -> void: wired.support_changed(at, 0)
	wired.mark_dirty([Vector3i.ZERO])
	wired.process_dirty(0)
	_check(items.support_strength_at(Vector3(8.0, 8.0, 8.0)) == 0.0, "no supports: strength 0")
	items._supports = ItemsScript._file_supports([[Vector3(8.0, 8.0, 8.0), 200.0, 1.0, 86400.0, 0.25, 0.0], [Vector3(4.0, 8.0, 8.0), 200.0, 1.0, 86400.0, 0.25, 0.0]])   # filed in every square their 200 m reaches
	_check(items.support_strength_at(Vector3(8.0, 8.0, 8.0)) == 1.0, "a new support at the spot gives full strength")
	_check(wired.tick(grace * 3, peers)["collapse"].is_empty(), "wired items: supported tunnel does not fall")
	var again: Watch = _watch()
	var again_items = ItemsScript.new()
	again.support_strength = again_items.support_strength_at
	again_items.support_changed = func(at: Vector3) -> void: again.support_changed(at, grace)
	again.mark_dirty([Vector3i.ZERO])
	again.process_dirty(0)
	again_items.support_changed.call(Vector3(8.0, 8.0, 8.0))      # no supports yet, so every cell is still short
	_check(int(again._cells.values()[0]["opened"]) == grace, "a changed support still too weak restarts the window through the items hook")

	# Fixed window (Dave 2026-10-22): 600 s quiet, then the cave-in duration of rumbling (clamped to 120..1200 s).
	var fixed: Watch = Watch.new()
	fixed.configure({"enabled": true, "collapse": true, "quiet_s": 600, "cave_in_s": 60})
	_check(fixed.cave_in_s == 120.0, "cave-in duration is clamped to at least 2 minutes")
	fixed.configure({"enabled": true, "collapse": true, "quiet_s": 600, "cave_in_s": 9999})
	_check(fixed.cave_in_s == 1200.0, "and to at most 20 minutes")
	fixed.configure({"enabled": true, "collapse": true, "quiet_s": 600, "cave_in_s": 1200})
	fixed.load_block = _tunnel
	fixed.surface_h = func(_x: float, _z: float) -> float: return 40.0
	fixed.mark_dirty([Vector3i.ZERO])
	fixed.process_dirty(0)
	_check(int(fixed._cells.values()[0]["grace_ms"]) == 1800000, "the window is 10 + 20 minutes whatever the width")
	_check(fixed.tick(590000, peers)["quake"].is_empty(), "quiet for the first 10 minutes")
	var rumble: Dictionary = fixed.tick(700000, peers)
	_check(rumble["quake"].size() == 1 and int(rumble["quake"][0][1]) == 2, "rumbling (creak) starts after the quiet part")
	var shake: Dictionary = fixed.tick(1500000, peers)
	_check(shake["quake"].size() == 1 and int(shake["quake"][0][1]) == 3, "then shaking")
	_check(fixed.tick(1800000, peers)["collapse"].size() >= 1, "and it falls at 30 minutes")

	# Natural caves never collapse (Dave 2026-10-23): when the ground as generated already had the void, no window starts.
	var cave: Watch = _watch()
	cave.load_natural = _tunnel                         # "as generated" has the same hollow: it was always there
	cave.mark_dirty([Vector3i.ZERO])
	cave.process_dirty(0)
	_check(cave.working_count() == 0, "a natural cave starts no window")
	var dug: Watch = _watch()
	dug.load_natural = func(_b: Vector3i) -> VoxelBuffer: return _solid_block()
	dug.mark_dirty([Vector3i.ZERO])
	dug.process_dirty(0)
	_check(dug.working_count() > 0, "a tunnel dug out of solid ground starts windows")
	var switched: Watch = _watch()
	switched.mark_dirty([Vector3i.ZERO])
	switched.process_dirty(0)
	switched.set_enabled(false)
	_check(switched.working_count() == 0 and not switched.enabled, "switched off in game: running windows are cleared")

	# Changing the cave-in time reaches windows that are already running (Dave 2026-10-23).
	var live: Watch = Watch.new()
	live.configure({"enabled": true, "collapse": true, "quiet_s": 600, "cave_in_s": 1200})
	live.load_block = _tunnel
	live.surface_h = func(_x: float, _z: float) -> float: return 40.0
	live.mark_dirty([Vector3i.ZERO])
	live.process_dirty(0)
	_check(int(live._cells.values()[0]["grace_ms"]) == 1800000, "a window starts at 10 + 20 minutes")
	live.set_cave_in_s(120.0, 100000)
	_check(int(live._cells.values()[0]["grace_ms"]) == 720000, "setting 2 minutes shortens the running window to 10 + 2")
	_check(live.tick(400000, peers)["collapse"].is_empty(), "300 s in: still quiet, nothing falls")
	var creak2: Dictionary = live.tick(620000, peers)
	_check(creak2["quake"].size() == 1 and int(creak2["quake"][0][1]) >= 2 and creak2["collapse"].is_empty(), "rumbling starts when the 10 quiet minutes are done")
	_check(live.tick(720000, peers)["collapse"].size() >= 1, "and it falls at 12 minutes")
	var past: Watch = Watch.new()
	past.configure({"enabled": true, "collapse": true, "quiet_s": 600, "cave_in_s": 1200})
	past.load_block = _tunnel
	past.surface_h = func(_x: float, _z: float) -> float: return 40.0
	past.mark_dirty([Vector3i.ZERO])
	past.process_dirty(0)
	past.set_cave_in_s(120.0, 1000000)
	_check(past.tick(1000100, peers)["collapse"].is_empty(), "past the new end: it does not fall at once")
	_check(past.tick(1090500, peers)["collapse"].size() >= 1, "it falls 90 s after the change (the minimum warning)")

	# Dripping ceilings (Dave 2026-10-23): water within 4 m above a ceiling makes it drip; further up or none does not.
	var wet: Watch = _watch()
	var level: Array = [0.0]                  # a lambda keeps the value it saw, so the level lives in an array
	wet.water_above = func(_x: float, _z: float) -> float: return level[0]
	var cells: Array = Stability.classify(_tunnel(Vector3i.ZERO), Vector3.ZERO, func(_x: float, _z: float) -> float: return 40.0)
	_check(not cells.is_empty() and cells[0].has("roof_y"), "classified cells carry their roof height")
	level[0] = float(cells[0]["roof_y"]) + 2.0
	wet.mark_dirty([Vector3i.ZERO])
	wet.process_dirty(0)
	var drip: Dictionary = wet.tick(1000, peers)
	_check(drip["leak"].size() == 1 and int(drip["leak"][0][0]) == 1 and (drip["leak"][0][1] as PackedVector3Array).size() > 0, "water 2 m above the ceiling: the player inside is sent drip points (not the far one)")
	_check(int((drip["leak"][0][2] as PackedByteArray)[0]) > 100, "and the closer the water, the heavier the drip")
	level[0] = float(cells[0]["roof_y"]) + 12.0
	var dry: Watch = _watch()
	dry.water_above = func(_x: float, _z: float) -> float: return level[0]
	dry.mark_dirty([Vector3i.ZERO])
	dry.process_dirty(0)
	_check(dry.tick(1000, peers)["leak"].is_empty(), "water 12 m above the ceiling: no drip")
	var none: Watch = _watch()
	none.water_above = func(_x: float, _z: float) -> float: return NAN
	none.mark_dirty([Vector3i.ZERO])
	none.process_dirty(0)
	_check(none.tick(1000, peers)["leak"].is_empty(), "no water above: no drip")

	_radius = 0.9
	var narrow: Watch = _watch()
	narrow.load_block = func(_b: Vector3i) -> VoxelBuffer: return _tunnel(Vector3i.ZERO)
	narrow.surface_h = func(_x: float, _z: float) -> float: return 14.0
	narrow.mark_dirty([Vector3i.ZERO])
	narrow.process_dirty(0)
	_check(narrow.working_count() == 0, "a narrow shallow tunnel never starts a window")

	var off: Watch = Watch.new()
	off.mark_dirty([Vector3i.ZERO])
	_check(off.tick(10, peers)["quake"].is_empty(), "switched off: nothing happens")
	print("test_tunnel_watch: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The creak reaches a player only near the tunnel, and warns once in plain words (Dave 31 Oct 2026).
func _near_and_warn(grace: int) -> void:
	var w: Watch = _watch()
	w.mark_dirty([Vector3i.ZERO])
	w.process_dirty(0)
	var cell_pos: Vector3 = (w._cells.values()[0] as Dictionary)["pos"]
	var far: Vector3 = cell_pos + Vector3(0.0, 0.0, 20.0)   # across the tunnel: along it, 20 m from the first cell is within QUAKE_NEAR_M of the last
	var near_peers: Dictionary = {1: cell_pos + Vector3(2.0, 0.0, 0.0), 2: far}
	var first: Dictionary = w.tick(int(float(grace) * 0.7), near_peers)
	_check(first["warn"].has(1) and not first["warn"].has(2), "the stage-2 warning goes to the player in the tunnel, not to one 20 m away")
	_check(first["quake"].size() == 1 and int(first["quake"][0][0]) == 1, "and so does the creaking: nothing reaches the player 20 m away through the rock")
	var second: Dictionary = w.tick(int(float(grace) * 0.72) + 600, near_peers)
	_check(second["warn"].is_empty(), "the warning is said once, not every half second")

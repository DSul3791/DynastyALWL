extends SceneTree

# Loose logs on dug ground (Dave's play test, 4 Dec 2026: "logs rolled down where the original terrain was not where the edited terrain is";
# "I expect it to roll down the terrain as it exists currently"). The log physics' ground copy is the ground as dug and filled (server_items
# _ground_top, log_physics refresh_ground), and a dig or fill wakes the logs over it (settle_loose_near), so a log dug under falls into the hole and a
# log beside a new slope rolls down it. The generated ground here is flat at 10 m; the digs are spheres worked out as the server's edited_ground does.
#   godot --headless --path . --script res://src/worldgen/tools/test_log_dug_ground.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const EditedGround := preload("res://src/stream/edited_ground.gd")
const LyingLogs := preload("res://src/shared/lying_logs.gd")

const DT := 1.0 / 60.0
const FLAT := 10.0

var failures: int = 0
var digs: Array = []   # [0 dig, centre, radius], oldest first: what ground_now answers


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func now_ground(x: float, z: float) -> float:
	return EditedGround.column_top(FLAT, digs, x, z) if not digs.is_empty() else FLAT


func make(dir: String):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	digs = []
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_carry = func(_p, _id): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(_x, _z): return FLAT   # the generated ground: never dug
	items.ground_now = now_ground                     # the ground as dug (the server's edited_ground.height)
	items.game_seconds = func(): return 5000.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "logdug01")
	items.report_position(1, Vector3(0.0, 50.0, 300.0))
	return items


func drop(w, at: Vector3, turn: float) -> int:
	var id: int = w._next_id
	w.drop_in_world(w.table.number_of("log_oak"), 1, at, 0, 0.0, turn)
	return id if w._items.has(id) else 0


func dig(w, centre: Vector3, radius: float) -> void:
	digs.append([0, centre, radius])
	w.settle_loose_near(centre, radius)


func step(w, frames: int) -> void:
	for n in range(frames):
		await physics_frame
		w._roll_tick(DT)


# Steps until the log has left the space (asleep with nothing awake near) or `frames` run out.
func settle(w, id: int, frames: int) -> void:
	for n in range(frames):
		if not w._logs.has(id):
			return

		await step(w, 1)


# The least clearance of the log's underside over the ground as dug, at its middle and both ends: about 0 when it rests on the ground (in a bowl it
# rests on its ends), well over 0 when it hangs in the air.
func gap(w, id: int) -> float:
	var it: Dictionary = w._items[id]
	var r: float = w._log_r(it)
	var c: Vector3 = it["pos"] + Vector3(0.0, r, 0.0)
	var a: Vector3 = LyingLogs.basis_of(float(it.get("rot_y", 0.0)), float(it.get("pitch", 0.0)), float(it.get("spin", 0.0))) * Vector3.RIGHT * (LyingLogs.LOG_HALF_M - r)
	var least: float = INF

	for p in [c, c + a, c - a]:
		least = minf(least, p.y - r - now_ground(p.x, p.z))

	return least


# The most any of its middle and both ends is inside the ground as dug.
func sink(w, id: int) -> float:
	var it: Dictionary = w._items[id]
	var r: float = w._log_r(it)
	var c: Vector3 = it["pos"] + Vector3(0.0, r, 0.0)
	var a: Vector3 = LyingLogs.basis_of(float(it.get("rot_y", 0.0)), float(it.get("pitch", 0.0)), float(it.get("spin", 0.0))) * Vector3.RIGHT * (LyingLogs.LOG_HALF_M - r)
	var worst: float = 0.0

	for p in [c, c + a, c - a]:
		worst = maxf(worst, now_ground(p.x, p.z) - (p.y - r))

	return worst


func _initialize() -> void:
	_run()


func _run() -> void:
	var across: float = PI * 0.5   # rot_y 90 degrees: the log lies along z and rolls along x

	# --- 1. Dug under: a log lying on the flat, out of the space, has a hole dug under its middle. It falls in and rests on the hole's floor ---
	var w = make("user://test_log_dug_under")
	var under: int = drop(w, Vector3(0.0, FLAT, 0.0), across)
	await settle(w, under, 240)
	check(under != 0 and not w._logs.has(under) and absf(float(w._items[under]["pos"].y) - FLAT) < 0.05, "a log dropped on the flat rests on it and leaves the space")
	dig(w, Vector3(0.0, FLAT + 0.5, 0.0), 2.5)   # a bowl 2 m deep at its middle, 4.9 m across at the top
	check(w._logs.has(under), "the dig under it wakes it")
	await settle(w, under, 600)
	var floor_y: float = now_ground(0.0, 0.0)
	check(float(w._items[under]["pos"].y) < FLAT - 1.0, "it fell into the hole (rests at %.2f m, the hole's floor %.2f, the old ground %.2f)" % [float(w._items[under]["pos"].y), floor_y, FLAT])
	check(gap(w, under) < 0.25 and sink(w, under) < 0.08, "it rests on the ground as dug: neither in the air (%.2f m over it) nor in it (%.2f m)" % [gap(w, under), sink(w, under)])
	w._logs.clear()
	w._finish_writer()

	# --- 2. Dug beside: a log asleep in the space beside where a hole is dug. The new slope under it rolls it down to the bottom ---
	w = make("user://test_log_dug_beside")
	var beside: int = drop(w, Vector3(3.0, FLAT, 0.0), across)
	await settle(w, beside, 240)
	w._log_body(beside, true)   # back in the space asleep, as _log_surround puts a neighbour back (no tick between, so it is still there at the dig)
	check(beside != 0 and w._logs.has(beside) and w._logs.asleep(beside), "a log lies asleep in the space on the flat")
	var cells_before: int = w._logs.cell_count()
	dig(w, Vector3(0.0, FLAT + 4.0, 0.0), 6.0)   # a wide hole 2 m deep whose side runs under the log: 1.2 m lower at its middle (x 3, slope 0.58), level ground from x 4.47
	check(w._logs.cell_count() == cells_before and cells_before > 0, "the ground copy round it is built again from the ground as dug (%d cells)" % w._logs.cell_count())
	check(w._logs.has(beside) and not w._logs.asleep(beside), "the dig beside it wakes it")
	await settle(w, beside, 900)
	var end: Vector3 = w._items[beside]["pos"]
	check(absf(end.x) < 2.0 and end.y < FLAT - 1.2, "it rolled down the new slope to the bottom of the hole (rests at x %.2f, y %.2f; the bottom is %.2f at x 0, the old ground %.0f)" % [end.x, end.y, now_ground(0.0, 0.0), FLAT])
	check(gap(w, beside) < 0.25 and sink(w, beside) < 0.08, "it rests on the ground as dug: neither in the air (%.2f m) nor in it (%.2f m)" % [gap(w, beside), sink(w, beside)])

	# --- 3. A log far from a dig is left alone ---
	var far: int = drop(w, Vector3(30.0, FLAT, 0.0), across)
	await settle(w, far, 240)
	dig(w, Vector3(0.0, FLAT + 0.5, 8.0), 1.0)
	check(not w._logs.has(far) and absf(float(w._items[far]["pos"].x) - 30.0) < 0.05, "a log 30 m from a dig is not woken or moved")
	w._logs.clear()
	w._finish_writer()

	# --- 4. The ground copy itself: a cell up while the ground changes under it is built again, one ground body still ---
	w = make("user://test_log_dug_cells")
	w._logs.ground_height = w._ground_top
	w._logs.ensure_ground(Vector3(7.0, FLAT, 7.0), 10.0)
	var up: int = w._logs.cell_count()
	digs.append([0, Vector3(7.0, FLAT, 7.0), 2.0])
	var before: float = float((w._logs._cells[Vector2i(0, 0)]["shape"] as HeightMapShape3D).map_data[7 * 16 + 7])
	var built: int = w._logs.refresh_ground(Vector3(7.0, FLAT, 7.0), 2.0)
	var after: float = float((w._logs._cells[Vector2i(0, 0)]["shape"] as HeightMapShape3D).map_data[7 * 16 + 7])
	check(absf(before - FLAT) < 0.01 and absf(after - (FLAT - 2.0)) < 0.01, "the cell holds the ground as dug after it is built again (at 7, 7: %.2f before, %.2f after; the dig's floor %.2f)" % [before, after, FLAT - 2.0])
	check(built >= 1 and w._logs.cell_count() == up and w._logs.ground_shape_count() == up, "refresh_ground builds the touched cells again and keeps every cell a shape of the one ground body (%d built, %d cells, %d shapes)" % [built, w._logs.cell_count(), w._logs.ground_shape_count()])
	check(w._logs.refresh_ground(Vector3(500.0, FLAT, 500.0), 2.0) == 0, "a change where no cell is up builds nothing")
	w._logs.clear()
	w._finish_writer()

	print("log dug ground: %d failures" % failures)
	quit(1 if failures > 0 else 0)

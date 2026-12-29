extends SceneTree

# The save check's rate (scan thread, 29 Dec 2026, /mnt/project-files/lane2/perf/SAVE_CHECK_PLAN.md): a big pass (SWEEP_BIG_IDS ids or more)
# is spread evenly over SWEEP_PASS_S by time, whatever the frame rate; it no longer walks at least 64 ids every frame. A small world keeps the
# 64 floor. A slice cut short carries its ids to the next frames. Every live id is looked at every pass.
#   godot --headless --path . --script res://src/worldgen/tools/test_save_sweep_rate.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0
var dir: String = "user://test_save_sweep_rate"


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make(count: int):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	var stone: int = items.table.number_of("stone")

	for k in count:
		items._items[items._next_id] = {"number": stone, "count": 1, "pos": Vector3(float(k % 200) * 7.0, 10.0, float(k / 200) * 7.0), "left": 1.0e9, "wear": 0}
		items._next_id += 1

	items.save_check_now()   # a pass begins from here
	return items


# Frames of `dt` as tick() runs the check (no time limit, so a slow test machine cuts no slice), until `passes_more` passes have begun.
# Returns [seconds, ids looked at].
func run_passes(items, dt: float, passes_more: int) -> Array:
	var from: int = items._sweep_passes
	var t: float = 0.0
	var ids: int = 0

	while items._sweep_passes < from + passes_more and t < 600.0:
		var want: int = items._sweep_slice(dt)
		items._save_sweep(want, 100000000)
		ids += items._sweep_did
		t += dt

	return [t, ids]


func _init() -> void:
	var big = make(20000)
	run_passes(big, 1.0 / 60.0, 1)   # to a pass start
	var at60: Array = run_passes(big, 1.0 / 60.0, 1)
	var at400: Array = run_passes(big, 1.0 / 400.0, 1)
	print("save sweep: a 20,000-item pass took %.2f s at 60 fps (%d ids), %.2f s at 400 fps (%d ids)" % [at60[0], at60[1], at400[0], at400[1]])
	check(absf(float(at60[0]) - ItemsScript.SWEEP_PASS_S) <= 0.5, "at 60 fps a big pass takes SWEEP_PASS_S (%.2f s)" % at60[0])
	check(absf(float(at400[0]) - ItemsScript.SWEEP_PASS_S) <= 0.5, "at 400 fps it takes the same time, not less (%.2f s)" % at400[0])
	check(int(at60[1]) >= 20000 and int(at400[1]) <= int(at60[1]) + 64, "every item looked at once a pass; no more ids at a higher frame rate (%d, %d)" % [at60[1], at400[1]])

	# A slice the 1 ms budget cut short: its ids carry to the next frames, so the pass still ends on time.
	var owed_was: float = big._sweep_owed
	var want: int = big._sweep_slice(1.0)   # a 1 s frame: about 1,333 ids
	big._save_sweep(want, 0)   # cut at once (after 8 ids)
	big._sweep_owed += float(want - big._sweep_did)   # as tick() does
	check(want > 1000 and big._sweep_did < want and big._sweep_owed >= float(want - big._sweep_did) + owed_was - 1.0, "a cut slice owes its ids to the next frames (%d of %d done)" % [big._sweep_did, want])

	# A change in place is seen within one pass, so the next save writes its area: at most SWEEP_PASS_S + SAVE_EVERY_S after it is made.
	run_passes(big, 1.0 / 60.0, 1)
	var id: int = big._items.keys()[123]
	var key: String = big.area_key_of(float(big._items[id]["pos"].x), float(big._items[id]["pos"].z))
	big._area_dirty = {}
	big._items[id]["count"] = 9
	run_passes(big, 1.0 / 60.0, 2)
	check(big._area_dirty.has(key), "a count changed in place marks its area within a pass (%s)" % key)

	# A small world keeps at least 64 ids a frame.
	var small = make(1000)
	check(small._sweep_slice(1.0 / 400.0) >= 64, "a small world still looks at 64 ids a frame (%d)" % small._sweep_slice(1.0 / 400.0))

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

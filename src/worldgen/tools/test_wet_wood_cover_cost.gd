extends SceneTree

# Wet-wood cover calls (perf thread, 30 Dec 2026; Lane A probe 81eda308: a town's log piles in rain made one cover call a log a pass, up to
# 1.2 s per 60 s): a loose piece in the rain keeps its cover answer for wet_wood.cover_keep_passes passes (default 4) while it does not move.
# The wear is the same as with a cover call every pass; a moved piece asks again; a roof over a pile counts from at most 4 passes later.
#   godot --headless --path . --script res://src/worldgen/tools/test_wet_wood_cover_cost.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

const DIR := "user://test_wet_wood_cover_cost"
const LOGS := 2000

var failures: int = 0
var rain: float = 0.5
var roof: float = 0.0
var calls: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(key: String):
	var f = ItemsScript.new()
	f.send_full = func(_p, _b): pass
	f.send_slots = func(_p, _b): pass
	f.send_world_items = func(_p, _a, _r): pass
	f.send_notice = func(_p, _t): pass
	f.setup(ItemTableScript.load_default(), DIR + "/" + key)
	f.ground_height = func(_x, _z): return 10.0
	f.rain_now = func(): return rain
	f.cover_at = func(p: Vector3):
		calls += 1
		return roof if p.x < 20.0 else 0.0   # the roof stands over the first half of the pile only
	return f


func add_logs(f, number: int) -> void:
	for n in LOGS:
		f._items[960000 + n] = {"number": number, "count": 1, "pos": Vector3(float(n % 40), 10.0, floorf(float(n) / 40.0) * 0.5), "left": 1.0e9, "wear": 0}


# One wet-wood pass, finished at once (the pass is spread over frames by wet_wood.budget_ms).
func one_pass(f) -> void:
	f._wood_tick(15.0)

	while not f._wood_job.is_empty():
		f._wood_tick(0.0)


func wear_of(f) -> Array:
	var out: Array = []

	for n in LOGS:
		out.append(int(f._items[960000 + n]["wear"]))

	return out


func _init() -> void:
	var a = make("kept")
	var cfg: Dictionary = a.table.wet_wood()
	var beech: int = a.table.number_of("log_beech")
	check(not cfg.has("cover_keep_passes") and ItemsScript.WOOD_COVER_KEEP_PASSES == 4, "the cover answer is kept 4 passes (code default)")
	add_logs(a, beech)
	roof = 2.0
	calls = 0
	one_pass(a)
	check(calls == LOGS, "the first pass in the rain asks each log's cover once (%d calls)" % calls)
	calls = 0
	one_pass(a); one_pass(a); one_pass(a)
	check(calls == 0, "the next 3 passes ask none (%d calls)" % calls)
	one_pass(a)
	check(calls == LOGS, "the 5th pass asks again (%d calls)" % calls)

	# The same wear as a cover call every pass (keep 1), the roof still for the whole run.
	var b = make("every")
	b.table.wet_wood()["cover_keep_passes"] = 1   # b's own item table (make loads cooking.json again)
	add_logs(b, beech)
	calls = 0

	for _n in 5:
		one_pass(b)

	check(calls == 5 * LOGS, "with keep 1 every pass asks (%d calls)" % calls)
	check(wear_of(a) == wear_of(b), "the kept answers give the same wear on every log")
	check(int(a._items[960000]["wear"]) < int(a._items[960039]["wear"]), "a log under the roof is drier than one in the open (%d, %d)" % [int(a._items[960000]["wear"]), int(a._items[960039]["wear"])])

	# A moved log asks again at once.
	calls = 0
	a._items[960039]["pos"] = Vector3(1.0, 10.0, 99.0)
	one_pass(a)
	check(calls == 1, "a moved log asks its cover again (%d calls)" % calls)

	# The roof taken away: the logs under it count as open from at most 4 passes later.
	roof = 0.0

	for _n in 4:
		one_pass(a)

	var full: int = a.table.wet_units(beech)
	check(int(a._items[960000]["wear"]) == full, "4 passes after the roof went, the log under it is wet again (%d of %d)" % [int(a._items[960000]["wear"]), full])

	# Pieces no pass looks at leave the kept answers.
	rain = 0.0
	one_pass(a); one_pass(a)
	check(a._wood_cover.is_empty() and a._wood_cover_was.is_empty(), "two dry passes later no answer is kept (%d, %d)" % [a._wood_cover.size(), a._wood_cover_was.size()])
	print("test_wet_wood_cover_cost: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)

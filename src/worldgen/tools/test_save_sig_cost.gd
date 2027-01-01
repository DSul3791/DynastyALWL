extends SceneTree

# The save hash of plain records (SAVE_COPY_PLAN.md row 1, 1 Jan 2027). Each save hashes every record of every dirty area (_save_sig_of,
# ~10k records in a town area). A record with no fire and no struct now takes _save_sig_plain, which makes none of the full path's four
# dictionaries. This test checks, over 10,000 mixed plain records (stones, wet and dry logs, countdowns), that the plain hash equals the full
# one, that both leave the record as it was (values and key order), and that the plain path takes less time. Prints the times.
#   godot --headless --path . --script res://src/worldgen/tools/test_save_sig_cost.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_save_sig_cost"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._dir = ""   # nothing is saved

	var stone: int = items.table.number_of("stone")
	var log_n: int = items.table.number_of("log_oak")
	check(items.table.wood_class(log_n) != "" and items.table.wood_class(stone) == "", "a log is wood and a stone is not")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012031
	var recs: Array = []

	for i in 10000:
		var it: Dictionary = {"number": log_n if i % 3 == 0 else stone, "count": 1 + i % 7, "pos": Vector3(rng.randf() * 128.0, 10.0, rng.randf() * 128.0)}

		if i % 2 == 0:
			it["left"] = rng.randf() * 1.0e6

		if i % 3 == 0:
			it["wear"] = rng.randi_range(0, 60)   # wet tenths; 0 is dry
		elif i % 5 == 0:
			it["wear"] = rng.randi_range(0, 100)   # a worn stone tool's wear: hashed as it is

		if i % 11 == 0:
			it["rot_y"] = rng.randf() * TAU

		recs.append(it)

	var differ: int = 0
	var touched: int = 0

	for it in recs:
		var before: Dictionary = it.duplicate(true)
		var keys: Array = it.keys()
		var plain: int = items._save_sig_of(it)

		if it != before or it.keys() != keys:
			touched += 1

		if plain != items._save_sig_full(it):
			differ += 1

		if it != before or it.keys() != keys:
			touched += 1

	check(differ == 0, "the plain hash equals the full hash for all 10,000 records (%d differ)" % differ)
	check(touched == 0, "both hashes leave each record as it was, key order too (%d changed)" % touched)

	# A change the save must see still changes the plain hash; a step within AREA_STEP_S or WOOD_WEAR_STEP does not.
	var one: Dictionary = {"number": log_n, "count": 2, "pos": Vector3(1.0, 10.0, 1.0), "left": 1000.0, "wear": 25}
	var sig0: int = items._save_sig_of(one)
	one["count"] = 3
	check(items._save_sig_of(one) != sig0, "a count change changes the hash")
	one["count"] = 2
	one["wear"] = 24
	check(items._save_sig_of(one) == sig0, "a wet tenth within its step does not")
	one["wear"] = 0
	check(items._save_sig_of(one) != sig0, "wet to dry does")

	var t0: int = Time.get_ticks_usec()

	for _k in 3:
		for it in recs:
			items._save_sig_full(it)

	var full_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()

	for _k in 3:
		for it in recs:
			items._save_sig_of(it)

	var plain_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("save sig: 30,000 plain records %.1f ms by the plain path vs %.1f ms by the full path" % [plain_ms, full_ms])
	check(plain_ms < 0.9 * full_ms, "the plain path takes under 0.9 of the full path's time (%.1f vs %.1f ms)" % [plain_ms, full_ms])
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

extends SceneTree

# Per-connection data goes when a player leaves; rules that must hold across a reconnect are kept by character (perf thread 1 Jan 2027:
# a multi-day server kept about 25 small entries for every connection it ever saw, and a reconnect, which gets a new peer id, reset the
# goblin raid gap).
#   - the raid gap holds for the same character on a new connection, not for another character, and ends after raid_gap_s;
#   - the animals' player rows carry the character key;
#   - peer_left erases the per-connection clocks (strike, shot, hints, ...) and the mines' and taming's marks, and keeps the animal-call
#     minute and the fitness idle grace, which are kept by character;
#   - the wolves forget a peer's speed marks.
#   godot --headless --path . --script res://src/worldgen/tools/test_peer_left_cleanup.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const RaidersScript := preload("res://src/stream/server_raiders.gd")
const WolvesScript := preload("res://src/stream/server_wolves.gd")
const DIR := "user://test_peer_left_cleanup"
const KEY := "leftcheck0001"

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	_raids()
	_items_left()
	var wolves = WolvesScript.new()
	wolves._peer_speed[3] = 2.0
	wolves._peer_last[3] = Vector3.ONE
	wolves.forget(3)
	check(not wolves._peer_speed.has(3) and not wolves._peer_last.has(3), "the wolves forget a peer's speed marks")
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _raids() -> void:
	var raiders = RaidersScript.new()
	raiders._clock = 5000.0
	var first: Dictionary = {"peer": 5, "key": "alice"}
	check(raiders.raid_due(first, 1800.0), "a player never raided is due")
	raiders.note_raid(first)
	check(not raiders.raid_due({"peer": 9, "key": "alice"}, 1800.0), "the same character on a new connection is not due again (reconnect)")
	check(raiders.raid_due({"peer": 9, "key": "bob"}, 1800.0), "another character is due")
	raiders._clock += 1801.0
	check(raiders.raid_due({"peer": 9, "key": "alice"}, 1800.0), "the gap ends after raid_gap_s")


func _items_left() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.9, 0.0))
	var rows: Array = items.wolf_info()
	check(rows.size() == 1 and str(rows[0].get("key", "")) == KEY, "the animals' player row carries the character key")

	var per_connection: Array = [items._last_fall, items._last_queue_act, items._last_strike, items._training_sent, items._work_level, items._swath_ms,
		items._last_shot, items._shoulder_sent, items._rake_at, items._dull_said, items._symptoms_seen, items._voice_last, items._snow_packed,
		items._pipe_lay_msec, items._night_last_pos, items._hint_origin, items._autoload_pressed, items._plan_batch, items._limp_sent, items._sick_sent,
		items._warmth_sent, items._death_cause, items._inn_told]

	for d in per_connection:
		(d as Dictionary)[1] = 1

	items._mines._told_ms[1] = 1

	if items.taming != null:
		items.taming.last_hit[1] = [7, 1]

	items._calls_at[KEY] = [1]
	items._train_fitness(1, 0.0, 100.0)   # 100 s at rest
	var rest_before: float = float(items._train_rest.get(KEY, -1.0))
	check(rest_before >= 100.0, "rest time is counted for the character (%.0f s)" % rest_before)
	items.peer_left(1)
	check(per_connection.all(func(d) -> bool: return not (d as Dictionary).has(1)), "peer_left erases every per-connection clock")
	check(not items._mines._told_ms.has(1), "and the mines' word time")
	check(items.taming == null or not items.taming.last_hit.has(1), "and taming's last hit")
	check(items._calls_at.has(KEY), "the animal-call minute is kept by character")
	items.peer_connected_hello(2, KEY)   # the same character back on a new connection
	items.report_position(2, Vector3(0.0, 10.9, 0.0))
	items._train_fitness(2, 0.0, 50.0)
	check(is_equal_approx(float(items._train_rest.get(KEY, -1.0)), rest_before + 50.0), "the idle grace carries on across the reconnect (%.0f s)" % float(items._train_rest.get(KEY, -1.0)))

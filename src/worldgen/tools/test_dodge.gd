extends SceneTree

# The dodge (R-COMBAT-DODGE, Dave 3 Dec 2026: "if someone hits control and a direction they should dodge in that direction"). No models.
# The client steps the player (terrain_client.gd _dodge_check); the server (server_items.gd dodge, exertion.json dodge):
#   1. counts a dodge: the body is held at the dodge's effort (the heart climbs, no stamina bar) and the goal event "dodge" counts;
#   2. keeps the cool-down: a second dodge sooner than cooldown_s counts for nothing;
#   3. refuses while swimming, knocked down, lying or sitting, and with no way given;
#   4. the numbers: about 2 m in a quarter second, slower than a run, one a second.
#   godot --headless --path . --script res://src/worldgen/tools/test_dodge.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_dodge"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func _init() -> void:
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
	items.peer_connected_hello(1, "dodgetest0001")
	items.report_position(1, Vector3(0.0, 10.9, 0.0))

	var cfg: Dictionary = items._exertion_cfg.get("dodge", {})
	var dist: float = float(cfg.get("distance_m", 0.0))
	var time_s: float = float(cfg.get("time_s", 0.0))
	check(dist >= 1.5 and dist <= 2.5 and time_s > 0.1 and time_s <= 0.4, "a dodge is about 2 m in a quarter second (%.1f m in %.2f s)" % [dist, time_s])
	check(time_s > 0.0 and dist / time_s < 9.0, "the step is slower than a run (9 m/s)")
	check(float(cfg.get("cooldown_s", 0.0)) >= 0.5 and float(cfg.get("effort", 0.0)) >= 1.0, "one at most every half second or more, and it works the body at least as hard as a run")

	items._action(1, Net.ACT_DODGE, 0, 0, 0, Vector3(1.0, 0.0, 0.0))
	var counts: Dictionary = items._goal_state_of(1).get("goal_counts", {})
	check(float(items._work_level.get(1, 0.0)) >= float(cfg.get("effort", 1.2)) and int(items._work_until.get(1, 0)) > Time.get_ticks_msec(), "a dodge holds the body at its effort (the heart climbs)")
	check(int(counts.get("event:dodge", 0)) == 1, "the goal event counts")

	check(not items.dodge(1, Vector3(0.0, 0.0, 1.0)), "a second dodge at once: no")
	items._dodge_ms[1] = Time.get_ticks_msec() - int(float(cfg.get("cooldown_s", 1.0)) * 1000.0) - 10
	check(items.dodge(1, Vector3(0.0, 0.0, 1.0)), "after the cool-down: yes")

	items._dodge_ms.erase(1)
	check(not items.dodge(1, Vector3.ZERO), "no way given: no")
	items.set_swimming(1, true)
	check(not items.dodge(1, Vector3(1.0, 0.0, 0.0)), "swimming: no")
	items.set_swimming(1, false)
	items._stance[1] = 3
	check(not items.dodge(1, Vector3(1.0, 0.0, 0.0)), "lying: no")
	items._stance[1] = 0
	items.hurt_player(1, 5.0, false, "moose", 10.0, "", 0.0, Vector3(-2.0, 10.9, 0.0))
	check(items.knocked_down(1) and not items.dodge(1, Vector3(1.0, 0.0, 0.0)), "knocked down: no")

	items._finish_writer()
	print("test_dodge: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)

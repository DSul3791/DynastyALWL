extends SceneTree

# BUG-011 (Dave 2026-11-04): running is 9 m/s (+50 percent), and the server's effort anchors move with the speed. R-MOVE-RUN-STRIDE (Dave 3 Dec 2026):
# the run's stride lengthens to keep up with the 9 m/s, fewer and longer steps, the planted foot stays put, and the footsteps and the camera bob follow its steps.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_run_speed.gd

const AvatarDriver := preload("res://src/client/character/avatar_driver.gd")

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var consts: Dictionary = load("res://scenes/terrain_client/terrain_client.gd").get_script_constant_map()
	var run: float = float(consts["RUN_SPEED"])
	_check(is_equal_approx(run, 9.0), "RUN_SPEED is 9 m/s (%.1f)" % run)
	_check(is_equal_approx(float(consts["WALK_SPEED"]), 3.2) and not consts.has("JOG_SPEED"), "two gaits (Dave 10 Nov 2026): the walk is the old 3.2 m/s jog, no jog")
	_check(is_equal_approx(float(consts["WALK_SPEED"]) * float(load("res://src/client/stance.gd").get_script_constant_map()["SPEED"][1]), 0.64), "crouching stays about 0.64 m/s")

	# The run clip is retimed to 6 m/s (dynasty_body.gd CLIP_MAP). R-MOVE-RUN-STRIDE (Dave 3 Dec 2026, "the stride should be longer and require less foot steps"):
	# faster the thighs swing wider (dynasty_leg_turn.gd _widen), so the clip plays slower than pace / 6 and the feet still keep up.
	var clip_cycle: float = 0.4667 * float(load("res://src/client/character/dynasty_body.gd").get_script_constant_map()["CLIP_MAP"]["run"][4])   # one stride, two steps
	_check(is_equal_approx(AvatarDriver.speed_scale("run", 6.0), 1.0) and is_equal_approx(AvatarDriver.run_stride(6.0), 1.0), "at 6 m/s the run clip plays as made, its own stride")
	_check(is_equal_approx(AvatarDriver.run_stride(run), 1.2) and is_equal_approx(AvatarDriver.speed_scale("run", run), run / (6.0 * 1.2)), "at 9 m/s a 1.2 wider stride, the clip at %.2fx (was 1.5x)" % AvatarDriver.speed_scale("run", run))
	_check(AvatarDriver.speed_scale("run", 4.8) < 1.0 and AvatarDriver.speed_scale("run", 4.8) >= 0.8, "a slowed runner still plays it slower")
	var cadence: float = 2.0 * AvatarDriver.speed_scale("run", run) / clip_cycle
	_check(cadence < 4.7 and AvatarDriver.run_step_m(run) > 1.95, "fewer, longer steps at 9 m/s: %.1f a second of %.2f m (were 5.3 of 1.71)" % [cadence, AvatarDriver.run_step_m(run)])

	# Footsteps follow the feet: the footstep length is the clip's own step, lengthened with the stride, at any running pace.
	var body_map: Dictionary = load("res://src/client/character/dynasty_body.gd").get_script_constant_map()["CLIP_MAP"]
	var clip_step_m: float = 6.0 * 0.4667 * float(body_map["run"][4]) / 2.0
	_check(absf(float(consts["STEP_M"][1]) - clip_step_m) < 0.05 and absf(AvatarDriver.RUN_STEP_M - clip_step_m) < 0.05, "the run's footstep at 6 m/s is the clip's own step (%.2f m)" % clip_step_m)

	for pace in [5.0, 7.5, run]:
		var steps_heard: float = pace / AvatarDriver.run_step_m(pace)
		var steps_drawn: float = 2.0 * AvatarDriver.speed_scale("run", pace) / clip_cycle
		_check(absf(steps_heard - steps_drawn) < 0.15, "%.1f m/s: %.2f footsteps a second, the feet land %.2f" % [pace, steps_heard, steps_drawn])

	_check(is_equal_approx(float(load("res://src/client/player_view.gd").get_script_constant_map()["STEP_M"][1]), float(consts["STEP_M"][1])), "other players' run footsteps use the same step")

	# The server's effort curve ends at the same speed.
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/exertion.json"))
	var anchors: Array = cfg["effort_by_speed"]
	_check(is_equal_approx(float(anchors[anchors.size() - 1][0]), run) and is_equal_approx(float(anchors[anchors.size() - 1][1]), 1.0), "effort 1.0 at the run speed in exertion.json")
	_check(is_equal_approx(float(anchors[1][0]), float(consts["WALK_SPEED"])) and float(anchors[1][1]) < float(cfg["rest_effort"]), "the walk anchor is at the walking speed and under rest_effort, so walking stays restful")
	_check(anchors.size() == 3, "three anchors: still, walk, run")
	print("run speed: %d failures" % failures)
	quit(1 if failures > 0 else 0)

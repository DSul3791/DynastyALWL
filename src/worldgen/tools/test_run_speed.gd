extends SceneTree

# BUG-011 (Dave 2026-11-04): running is 9 m/s (+50 percent), and the server's effort anchors move with the speed. R-MOVE-RUN-STRIDE (Dave 3 and 4 Dec 2026):
# a sprint's long strides at about 3.7 steps a second, the planted toes keep up, and the footsteps and the camera bob follow its steps.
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
	_check(is_equal_approx(float(consts["WALK_SPEED"]) * float(load("res://src/client/stance.gd").get_script_constant_map()["SPEED"][1]), 2.8), "crouching is 2.8 m/s, just under the walk (R-MOVE-CROUCH-PACE)")
	# The crouched walks keep their feet on the ground at that pace (no sliding): the clip plays at pace / 0.9, not held at the old 1.6x cap.
	for crouch_clip in ["crouch_walk", "crouch_walk_back", "crouch_walk_left", "crouch_walk_right", "crouch_walk_torch"]:
		_check(is_equal_approx(AvatarDriver.speed_scale(crouch_clip, 2.8), 2.8 / AvatarDriver.CROUCH_CLIP_PACE), "%s plays at %.2fx at 2.8 m/s" % [crouch_clip, AvatarDriver.speed_scale(crouch_clip, 2.8)])

	# R-MOVE-RUN-STRIDE (Dave 4 Dec 2026, "the running cadence is still way to fast like I have little short legs"): a run lands on the ball of the foot, whose
	# toes move back under the body at about 8.6 m/s as the clip is retimed (8.9 Body A, 8.0 Body B, offline from the glbs); the clip plays at pace / 8.6, not / 6.
	var clip_cycle: float = 0.4667 * float(load("res://src/client/character/dynasty_body.gd").get_script_constant_map()["CLIP_MAP"]["run"][4])   # one stride, two steps
	_check(is_equal_approx(AvatarDriver.RUN_CLIP_PACE, 8.6) and absf(AvatarDriver.speed_scale("run", run) - run / 8.6) < 0.001, "at 9 m/s the run clip plays at %.2fx (was 1.5x, then 1.25x)" % AvatarDriver.speed_scale("run", run))
	_check(is_equal_approx(AvatarDriver.speed_scale("run", 5.0), 5.0 / 8.6), "a runner slowed to 5 m/s plays it slower still, the toes keeping up")
	var cadence: float = 2.0 * AvatarDriver.speed_scale("run", run) / clip_cycle
	_check(cadence > 3.4 and cadence < 4.0, "a sprint's cadence at 9 m/s: %.2f steps a second (were 5.3)" % cadence)

	# Footsteps follow the feet: the footstep length is the clip's own step at any running pace it plays.
	var clip_step_m: float = AvatarDriver.RUN_CLIP_PACE * clip_cycle / 2.0
	_check(absf(float(consts["STEP_M"][1]) - clip_step_m) < 0.03 and clip_step_m > 2.3, "the run's footstep is the clip's own step (%.2f m, table %.2f)" % [clip_step_m, float(consts["STEP_M"][1])])

	for pace in [5.0, 7.5, run]:
		var steps_heard: float = pace / float(consts["STEP_M"][1])
		var steps_drawn: float = 2.0 * AvatarDriver.speed_scale("run", pace) / clip_cycle
		_check(absf(steps_heard - steps_drawn) < 0.1, "%.1f m/s: %.2f footsteps a second, the feet land %.2f" % [pace, steps_heard, steps_drawn])

	_check(is_equal_approx(float(load("res://src/client/player_view.gd").get_script_constant_map()["STEP_M"][1]), float(consts["STEP_M"][1])), "other players' run footsteps use the same step")

	# The server's effort curve ends at the same speed.
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/exertion.json"))
	var anchors: Array = cfg["effort_by_speed"]
	_check(is_equal_approx(float(anchors[anchors.size() - 1][0]), run) and is_equal_approx(float(anchors[anchors.size() - 1][1]), 1.0), "effort 1.0 at the run speed in exertion.json")
	_check(is_equal_approx(float(anchors[1][0]), float(consts["WALK_SPEED"])) and float(anchors[1][1]) < float(cfg["rest_effort"]), "the walk anchor is at the walking speed and under rest_effort, so walking stays restful")
	_check(anchors.size() == 3, "three anchors: still, walk, run")
	print("run speed: %d failures" % failures)
	quit(1 if failures > 0 else 0)

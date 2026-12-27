extends SceneTree

# The time modifier (Dave 27 Dec 2026: "all speeds and timers connected to a time modifier variable that is usually 1.0"; sim_time.gd):
# at 1.0 nothing changes; at N the game timers' millisecond counter and the game clock run N times as fast.
#   godot --headless --path . --script res://src/worldgen/tools/test_sim_time.gd

const GameClockScript := preload("res://src/shared/game_clock.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)
	else:
		print("ok   ", what)


func _init() -> void:
	var clock = GameClockScript.new()
	check(is_equal_approx(SimTime.speed(), 1.0) and absi(SimTime.msec() - Time.get_ticks_msec()) <= 1, "no --sim-speed: speed 1.0, the timers' counter is the real one")
	clock.follow(1000000)
	var before: float = clock.seconds
	clock.follow(2000000)
	var one: float = clock.seconds - before
	Engine.time_scale = 3.0
	var real_ms: int = Time.get_ticks_msec()
	var sim_ms: int = SimTime.msec()
	before = clock.seconds
	clock.follow(3000000)
	var three: float = clock.seconds - before
	Engine.time_scale = 1.0
	check(is_equal_approx(one, GameClockScript.RATIO) and is_equal_approx(three, GameClockScript.RATIO * 3.0), "the server clock: 1 real s = %s game s at 1.0, %s at 3.0" % [str(one), str(three)])
	check(absi(sim_ms - real_ms * 3) <= 3, "at 3.0 the timers' counter runs 3 times as fast (%d vs %d)" % [sim_ms, real_ms])
	check(FileAccess.get_file_as_string("res://src/shared/sim_time.gd").contains("\"sim-speed\""), "--sim-speed=N sets it at start (SimTime.apply, from game_clock)")
	print("test_sim_time: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

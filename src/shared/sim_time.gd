class_name SimTime
extends RefCounted

# The one time modifier (Dave 27 Dec 2026: "would it be possible to have all speeds and timers connected to a time modifier variable that is
# usually 1.0"). speed() is Engine.time_scale: Godot scales every frame and physics delta by it (walking, animals, work steps, fires, Timers).
# The game clock (game_clock.gd) and every gameplay timer on the real-time millisecond counter read msec(), which runs speed() times as fast.
# A process started with --sim-speed=N (a test run with no player; normal play never sets it) runs everything N times as fast: apply() sets
# Engine.time_scale, raises the physics ticks by N so each physics step stays the same length (no body passes through a wall), and uncaps the
# frame rate. Not scaled, by design: network, login and stream timers (they talk to the client, the OS or the AI service in real time), the
# per-frame CPU budgets (Time.get_ticks_usec inside one frame: they cap the work a frame, not game time; at N the server needs N times the frames
# to do the same work a game hour) and real-date stamps (Time.get_unix_time_from_system).

static var _applied: bool = false


# Once a process: --sim-speed=N from the command line (default 1.0: nothing changes).
static func apply() -> void:
	if _applied:
		return

	_applied = true
	var n: float = float(AppConfig.get_command_line_value("sim-speed", "1.0"))

	if n <= 0.0 or is_equal_approx(n, 1.0):
		return

	var ticks: int = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	var steps: int = int(ProjectSettings.get_setting("physics/common/max_physics_steps_per_frame", 8))
	Engine.time_scale = n
	Engine.physics_ticks_per_second = int(round(float(ticks) * n))
	Engine.max_physics_steps_per_frame = int(ceil(float(steps) * n))
	Engine.max_fps = 0
	print("sim speed x%s: time scale %s, physics ticks %d" % [str(n), str(Engine.time_scale), Engine.physics_ticks_per_second])


static func speed() -> float:
	return Engine.time_scale


# The real-time millisecond counter at the sim speed: use it for game timers in place of Time.get_ticks_msec (at 1.0 the same value).
static func msec() -> int:
	return int(float(Time.get_ticks_msec()) * Engine.time_scale)

extends SceneTree

# The server's check of running speed (docs/TODO.md Piece 0b, ideas triage 5 Dec 2026 line 11): speed_watch.gd writes one "Speed:" line for a
# player who outruns every gait over a 2 s window, and nothing for a walk, a run, a knock, a teleport or admin flying. It only watches.
#   godot --headless --path . --script res://src/worldgen/tools/test_speed_watch.gd

const SpeedWatch := preload("res://src/stream/speed_watch.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


# Reports every 0.2 s for `seconds` at `mps` along +x (with `burst_m` added once, halfway): the lines written.
func run(watch, peer: int, mps: float, seconds: float, exempt: bool = false, burst_m: float = 0.0, start_ms: int = 1000) -> Array:
	var lines: Array = []
	var at: Vector3 = Vector3(100.0, 5.0, -40.0)
	var steps: int = int(seconds / 0.2)

	for n in range(steps + 1):
		if n == floori(steps / 2.0):
			at.x += burst_m

		var line: String = watch.note(peer, at + Vector3(mps * 0.2 * n, sin(float(n)) * 0.5, 0.0), start_ms + n * 200, exempt)

		if line != "":
			lines.append(line)

	return lines


func _init() -> void:
	var client: String = FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd")
	var at: int = client.find("const RUN_SPEED := ")
	var run_speed: float = float(client.substr(at + 19, 6).split(" ")[0])
	check(run_speed > 0.0 and is_equal_approx(SpeedWatch.TOP_MPS, run_speed * 1.5), "the top is 1.5 x the client's RUN_SPEED (%.1f)" % run_speed)

	check(run(SpeedWatch.new(), 1, 3.2, 10.0).is_empty(), "a walk writes nothing")
	check(run(SpeedWatch.new(), 1, 9.0, 10.0).is_empty(), "a run writes nothing")
	check(run(SpeedWatch.new(), 1, 9.0, 10.0, false, 5.0).is_empty(), "a run with a 5 m knock or slide in it writes nothing")
	check(run(SpeedWatch.new(), 1, 9.0, 10.0, false, 400.0).is_empty(), "a run with a respawn jump in it writes nothing")
	check(run(SpeedWatch.new(), 1, 30.0, 10.0, true).is_empty(), "admin flying at 30 m/s writes nothing")
	var fast: Array = run(SpeedWatch.new(), 1, 20.0, 10.0)
	check(fast.size() == 1 and str(fast[0]).begins_with("Speed: peer 1 moved") and str(fast[0]).contains("watched only"), "20 m/s for 10 s: one line (%s)" % str(fast))

	var watch = SpeedWatch.new()
	check(run(watch, 1, 20.0, 4.0).size() == 1 and run(watch, 1, 20.0, 4.0, false, 0.0, 6000).is_empty(), "a second burst within 30 s writes no second line")
	check(run(watch, 2, 20.0, 4.0).size() == 1, "another player is watched on their own")
	watch.forget(1)
	check(run(watch, 1, 20.0, 4.0, false, 0.0, 12000).size() == 1, "after leaving and coming back, the player is watched afresh")

	# TODO 12: the raised-shield flag counts only at a walking pace (server_items.gd _raised_shield_slot asks walking()).
	var pace = SpeedWatch.new()
	check(pace.walking(5) and pace.recent_mps(5) == 0.0, "no reports yet: walking")
	run(pace, 5, 3.2, 2.0)
	check(pace.walking(5) and absf(pace.recent_mps(5) - 3.2) < 0.2, "a walk is a walk (%.2f m/s)" % pace.recent_mps(5))
	run(pace, 6, 9.0, 2.0)
	check(not pace.walking(6) and absf(pace.recent_mps(6) - 9.0) < 0.3, "a run is not (%.2f m/s)" % pace.recent_mps(6))
	for k in range(6):
		pace.note(6, Vector3(118.0, 5.0, -40.0), 3200 + k * 200)   # stopped where the run ended (x 100 + 9 x 2)
	check(pace.walking(6), "a second after stopping, the shield counts again")
	run(pace, 7, 30.0, 2.0, true)
	check(pace.walking(7), "admin flying is not watched")
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd")
	var at2: int = src.find("func _raised_shield_slot(")
	check(at2 > 0 and src.substr(at2, 300).contains("_speed_watch.walking(peer)"), "the server's raised shield asks for a walking pace")

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)

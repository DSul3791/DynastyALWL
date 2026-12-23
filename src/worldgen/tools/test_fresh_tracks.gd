extends SceneTree

# Fresh tracks (hunting thread, 23 Nov 2026): a drawn animal's footfalls near the player leave prints that fade over life_s (longer with
# Tracking); birds leave none; steps far off leave none; never more than max_prints.
#   godot --headless --path . --script res://src/worldgen/tools/test_fresh_tracks.gd

const TracksScript := preload("res://src/client/fresh_tracks.gd")
const WeatherLook := preload("res://src/client/weather_look.gd")   # feed_walkers: the boot prints' walkers

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var t = TracksScript.new()
	var c: Dictionary = t.cfg
	t.player_at = func() -> Vector3: return Vector3.ZERO
	check(t.shape_of.get("deer", "") == "hoof" and t.shape_of.get("wolf", "") == "paw" and t.shape_of.get("rabbit", "") == "hop", "deer hoof, wolf paw, rabbit hop")

	for n in 6:
		t.on_step("deer", Vector3(2.0 + float(n) * 0.8, 1.0, 3.0), 1000 + n * 300)

	check(t.shown() == 6, "a walking deer near the player leaves a print a step (%d)" % t.shown())
	check(absf(float(t.marks[5][1])) < 0.01, "heading east along its steps (yaw %.2f)" % float(t.marks[5][1]))
	check(absf(float(t.marks[0][1])) < 0.01, "the first print of the walk learns its heading from the second")
	var lone = TracksScript.new()
	lone.player_at = func() -> Vector3: return Vector3.ZERO
	lone.on_step("deer", Vector3(2.0, 0.0, 2.0), 1000)
	check(not TracksScript.read_text(lone.marks[0], 100, 1000, c).contains("heading"), "a single footfall gives no heading, even to a master tracker")
	lone.on_step("deer", Vector3(5.0, 0.0, 2.0), 1300)   # a herd neighbour 3 m off, not this deer's next step
	check(is_nan(float(lone.marks[1][1])) and is_nan(float(lone.marks[0][1])), "a step of another deer 3 m away gives no heading rather than a wrong one")
	lone.on_step("dog", Vector3(1.0, 0.0, 1.0), 1400)
	lone.on_step("dog", Vector3(1.8, 0.0, 1.0), 1700)
	check(lone.shown() == 2, "a dog at heel leaves no prints (it would crowd out the wild trail and the E key)")
	check(TracksScript.read_text(lone.marks[0], 1, 1000 + 20000, c).contains("just now") and TracksScript.read_text(lone.marks[0], 1, 1000 + 200000, c).contains("minutes"), "just now, then minutes ago")
	lone.free()
	# Review 23 Nov: two of a kind close together. A step with two same-kind footfalls within a stride could be either animal's: no heading.
	var pair = TracksScript.new()
	pair.player_at = func() -> Vector3: return Vector3.ZERO
	pair.on_step("rabbit", Vector3(2.0, 0.0, 2.0), 1000)
	pair.on_step("rabbit", Vector3(4.5, 0.0, 2.0), 1100)   # a second rabbit 2.5 m off: past a stride, no heading
	pair.on_step("rabbit", Vector3(3.2, 0.0, 2.0), 1200)   # within a stride of both: whose step is it?
	check(is_nan(float(pair.marks[2][1])), "a step a stride from two of its kind gives no heading rather than a wrong one")
	# Expiry from the front moves the indexes of the recent footfalls with it: a new walk's heading goes to its own first print.
	var old = TracksScript.new()
	old.player_at = func() -> Vector3: return Vector3.ZERO
	var life_ms: int = int(TracksScript.life_s(0, c) * 1000.0)
	old.on_step("wolf", Vector3(-8.0, 0.0, -8.0), 0)
	old.on_step("wolf", Vector3(-12.0, 0.0, -8.0), 100)
	old.on_step("deer", Vector3(2.0, 0.0, 2.0), life_ms + 50)   # the first print of a deer's walk, as the wolf's prints run out
	old.update(life_ms + 150)
	check(old.shown() == 1 and is_nan(float(old.marks[0][1])), "the old prints are gone, the deer's first print has no heading yet")
	old.on_step("deer", Vector3(2.0, 0.0, 3.0), life_ms + 400)
	check(old.shown() == 2 and absf(float(old.marks[0][1]) - PI * 0.5) < 0.01, "its second step gives its own first print the heading (south)")
	pair.free()
	old.free()
	t.on_step("deer", Vector3(6.2, 1.0, 3.1), 2900)
	check(t.shown() == 6, "a step 0.2 m from the last one (a shuffle) leaves no print")
	t.on_step("duck", Vector3(1.0, 1.0, 1.0), 3000)
	t.on_step("deer", Vector3(float(c["draw_m"]) + 5.0, 1.0, 0.0), 3100)
	check(t.shown() == 6, "a duck and a deer past draw_m leave nothing")
	var near: Array = t.readable(Vector3(5.0, 1.0, 3.0), 3000)
	check(not near.is_empty(), "a fresh print near the player can be read")
	var plain: String = TracksScript.read_text(t.mark_at(int(near[0][0])), 1, 3000, c)
	check(plain.begins_with("Deer prints") and plain.contains("just now") and not plain.contains("heading"), "untrained: whose and how fresh (%s)" % plain)
	check(TracksScript.read_text(t.mark_at(int(near[0][0])), int(c["read_way_level"]), 3000, c).contains("heading east"), "at read_way_level: which way it went")
	check(TracksScript.read_text([Vector3.ZERO, 0.0, 0, "paw", "wolf"], 1, 1000, c).contains(str(c["read"]["warning"])), "a wolf's prints warn")
	check(not TracksScript.read_text([Vector3.ZERO, 0.0, 0, "paw", "dog"], 1, 1000, c).contains(str(c["read"]["warning"])), "a dog's prints do not")
	check(TracksScript.read_text([Vector3.ZERO, 0.0, 0, "hoof", "deer"], 1, 600000, c).contains("a while ago"), "an old print says so")
	t.update(3200)
	check(t._nodes.has("hoof") and (t._nodes["hoof"] as MultiMeshInstance3D).multimesh.instance_count == 6, "the prints are drawn")
	var life0: float = TracksScript.life_s(0, c)
	check(TracksScript.life_s(100, c) > life0 and is_equal_approx(TracksScript.life_s(100, c), life0 * float(c["life_mult"])), "a tracker sees them longer")
	t.update(1000 + int(life0 * 1000.0) + 2000)
	check(t.shown() == 0 and (t._nodes["hoof"] as MultiMeshInstance3D).multimesh.instance_count == 0, "gone after life_s")

	for n in int(c["max_prints"]) + 50:
		t.on_step("rabbit", Vector3(float(n % 20) * 0.7, 0.0, 0.0), 100000 + n * 10)

	check(t.shown() == int(c["max_prints"]), "never more than max_prints (%d)" % t.shown())
	t.free()
	_snow_checks(c)
	process_frame.connect(_walker_checks, CONNECT_ONE_SHOT)   # nodes added to root join the tree on the first frame (global_position)


func _finish() -> void:
	print("test_fresh_tracks: ", "PASS" if failures == 0 else "FAIL %d" % failures)
	quit(1 if failures > 0 else 0)


# Tracks in snow (winter life plan, 22 Dec 2026): on snow a print lasts snow.life_s, shows from snow.draw_m and a snowfall fills it;
# people leave boot prints on snow only, one every boot_gap_m, read with no name.
func _snow_checks(c: Dictionary) -> void:
	var sn: Dictionary = c["snow"]
	var s = TracksScript.new()
	s.player_at = func() -> Vector3: return Vector3.ZERO
	s.on_walk("me", Vector3(0.0, 0.0, 0.0), 1000)
	s.on_walk("me", Vector3(2.0, 0.0, 0.0), 2000)
	check(s.shown() == 0, "off snow a walker leaves no boot prints")
	s.ground_snow = 1.0
	s.on_step("deer", Vector3(float(c["draw_m"]) + 10.0, 0.0, 0.0), 3000)
	check(s.shown() == 1, "on snow a deer shows from snow.draw_m (%.0f m), past the bare draw_m" % float(sn["draw_m"]))
	s.on_walk("me", Vector3(0.0, 0.0, 0.0), 3000)
	s.on_walk("me", Vector3(0.5, 0.0, 0.0), 3250)
	s.on_walk("me", Vector3(1.0, 0.0, 0.0), 3500)
	s.on_walk("me", Vector3(1.5, 0.0, 0.0), 3750)
	s.on_walk("me", Vector3(2.0, 0.0, 0.0), 4000)
	s.on_walk("tom", Vector3(10.0, 0.0, 0.0), 4000)
	s.on_walk("tom", Vector3(10.0, 0.0, 9.0), 4250)   # a jump (respawn): a new line, no print
	check(s.shown() == 3 and str(s.marks[1][3]) == "boot" and str(s.marks[2][3]) == "boot", "a walker on snow leaves a boot print every %.2f m; a jump starts a new line (%d)" % [float(sn["boot_gap_m"]), s.shown()])
	check(absf(float(s.marks[1][1])) < 0.01, "a boot print points the way walked (east)")
	var boot: String = TracksScript.read_text(s.marks[1], int(c["read_way_level"]), 4000, c)
	check(boot.begins_with("Boot prints") and boot.contains("heading east") and not boot.contains(str(c["read"]["warning"])), "a boot print reads with no name and no warning (%s)" % boot)
	var bare_life_ms: float = TracksScript.life_s(0, c) * 1000.0
	s.update(4000 + int(bare_life_ms) + 1000)
	check(s.shown() == 3, "on snow the prints outlast the bare life_s")
	s.update(4000 + int(float(sn["life_s"]) * 1000.0) + 2000)
	check(s.shown() == 0, "and are gone after snow.life_s")
	s.on_step("deer", Vector3(2.0, 0.0, 2.0), 3000000)
	s.update(3000100)
	s.snowing = 1.0
	s.update(3000100 + int(float(sn["life_s"]) * 1000.0 / float(sn["fill_x"])) + 1000)
	check(s.shown() == 0, "a snowfall fills a print in snow.life_s / fill_x")
	check(s._nodes.has("boot") and (s._nodes["boot"] as MultiMeshInstance3D).multimesh.mesh != null, "boot prints have their own mesh")
	s.on_walk("far", Vector3(float(sn["draw_m"]) + 5.0, 0.0, 0.0), 3400000)
	s.on_walk("far", Vector3(float(sn["draw_m"]) + 6.0, 0.0, 0.0), 3400250)
	check(s.shown() == 0, "a walker past snow.draw_m leaves no boot print")
	# Lane B 23 Dec: a run (9 m/s) seen at a slow frame (0.5 s) is no jump; the prints fill each 4.5 m step, one every boot_gap_m.
	var run = TracksScript.new()
	run.player_at = func() -> Vector3: return Vector3.ZERO
	run.ground_snow = 1.0

	for n in 4:
		run.on_walk("me", Vector3(4.5 * float(n), 0.0, 0.0), 1000 + n * 500)

	check(run._boots == floori(13.5 / float(sn["boot_gap_m"])), "a run at a slow frame leaves a full line of boot prints (%d)" % run._boots)
	var stood: int = run._boots

	for n in 40:
		run.on_walk("me", Vector3(13.5, 0.0, 0.0), 3000 + n * 250)

	run.on_walk("me", Vector3(-30.0, 0.0, 0.0), 13250)   # stood 10 s, then a respawn 43.5 m away (within draw_m)
	check(run._boots == stood, "standing still, then a respawn far off, lays no prints (%d)" % (run._boots - stood))
	run.free()
	# Boot prints never crowd out an animal's line: at most boot_max of them, the oldest boot print goes first.
	s.on_step("deer", Vector3(1.0, 0.0, 5.0), 3500000)
	s.on_walk("me", Vector3(0.0, 0.0, 0.0), 3500000)

	for n in int(sn["boot_max"]) + 20:
		s.on_walk("me", Vector3(0.0, 0.0, float(n + 1) * 0.8 - 30.0 * floorf(float(n + 1) * 0.8 / 30.0)), 3500000 + (n + 1) * 250)

	check(s._boots == int(sn["boot_max"]) and str(s.marks[0][4]) == "deer", "at most boot_max boot prints; the deer's print stays (%d boots)" % s._boots)
	s.free()
	_client_stub = StubClient.new()
	var tracks = TracksScript.new()
	tracks.ground_snow = 1.0
	var client: StubClient = _client_stub
	client.fresh_tracks = tracks
	client.body = Node3D.new()
	client.body.position = Vector3(0.0, 0.9, 0.0)
	client.trail_signs = StubSigns.new()
	client._player_view = StubPlayers.new()
	var other := Node3D.new()
	other.position = Vector3(3.0, 0.9, 0.0)
	client._player_view.add(7, other)
	var roofed := Node3D.new()
	roofed.position = Vector3(-3.0, 0.9, 0.0)   # under a roof: the ray meets the roof at 3 m
	client._player_view.add(8, roofed)
	root.add_child(client.body)
	root.add_child(other)
	root.add_child(roofed)


var _client_stub: StubClient = null


# The walkers weather_look feeds (first frame, nodes in the tree): this player (body middle) and another drawn player (drawn from the body's
# middle too), feet on the ground; none under a roof.
func _walker_checks() -> void:
	var client: StubClient = _client_stub
	var tracks = client.fresh_tracks
	check(WeatherLook.feed_walkers(client, 1000) == 2 and tracks._walkers.has("me") and tracks._walkers.has("p7") and not tracks._walkers.has("p8"), "this player and another player on the ground walk; none under a roof")
	tracks.free()
	_finish()


class StubSigns extends RefCounted:
	var ground_height: Callable = func(x: float, _z: float) -> float: return 3.0 if x < -1.0 else 0.0


class StubPlayers extends RefCounted:
	var _bodies: Dictionary = {}   # the name player_view.gd uses (weather_look.feed_walkers reads it)

	func add(peer: int, node: Node3D) -> void:
		_bodies[peer] = {"node": node}


class StubClient extends RefCounted:
	var fresh_tracks
	var body: Node3D
	var trail_signs
	var _player_view

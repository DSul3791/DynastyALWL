extends SceneTree

# Traps catch up after a night slept through (Dave 1 Dec 2026: "if you choose to sleep at night all traps and such should do all their hourly
# checks once you check them"; R-HUNT-TRAP-CATCH-UP). The night skip passes the hours with the players lying beside their traps; at dawn a snare on
# a run and a baited bird trap each roll every game hour of the night. The bird trap: no bait, no chance; 5% a game hour; less near anything
# built (the full chance 30 m clear, none at 5 m); a catch eats all the bait.
#   godot --headless --path . --script res://src/worldgen/tools/test_trap_catch_up.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const DIR := "user://test_trap_catch_up"

var passes: int = 0
var failures: int = 0
var clock: Array = [22.0 * 3600.0 + 100.0 * 86400.0]
var said: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func lay(items, at: Vector3, kind: String) -> int:
	var id: int = items._next_id
	items._next_id += 1
	items._items[id] = {"number": items.table.number_of(kind), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": kind, "yaw": 0.0}}
	items._traps.on_placed(1, id)
	items._zone_add(id)
	return id


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 11
	items.peer_connected_hello(1, "catchup-key-0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var traps = items._traps

	# The data (Dave 1 Dec 2026): no roll when a bird walks past; 5% each game hour once baited; birds keep away from built things.
	var bird: Dictionary = traps.of("bird_trap_set")
	check(float(bird.get("base_chance", 1.0)) == 0.0 and bool(bird.get("hourly", false)) and is_equal_approx(float(bird.get("away_per_hour", 0.0)), 0.05), "a bird trap rolls 5% each game hour, not when a bird walks past")
	check(bool(bird.get("bait_needed", false)) and float(bird.get("shy_full_m", 0.0)) == 30.0 and float(bird.get("shy_step_m", 0.0)) == 5.0 and is_equal_approx(float(bird.get("shy_step_drop", 0.0)), 0.01), "it needs bait; full chance 30 m from anything built, 1% less for each 5 m nearer")

	# Dave: "at 30m they get the full 5% per hour. if they are closer than 30m the chance drops by 1% per 5 meters"; placing says how near.
	var shy_at: Vector3 = Vector3(300.0, 10.0, 0.0)
	said.clear()
	var shy_trap: int = lay(items, shy_at, "bird_trap_set")
	check(is_equal_approx(traps.shy_factor(shy_trap, bird), 1.0) and said.has(str(bird["say_clear"]) % 5), "nothing built within 30 m: the full 5%%, and placing it says so (%s)" % str(said))
	items._items.erase(shy_trap)
	var fire: int = items._next_id
	items._next_id += 1
	items._items[fire] = {"number": 0, "count": 1, "pos": shy_at + Vector3(17.5, 0.0, 0.0), "left": 1.0e9, "fire": {"state": 0, "burn_left": 0.0, "covered": false, "recheck": 0.0}}
	said.clear()
	shy_trap = lay(items, shy_at, "bird_trap_set")
	check(absf(traps.shy_factor(shy_trap, bird) - 0.4) < 0.01, "a campfire 17.5 m away: 2%% (%.2f of the 5%%)" % traps.shy_factor(shy_trap, bird))
	check(said.has(str(bird["say_nearest"]) % ["Fire", 18, 2]), "placing it names the nearest built thing, how far, and the chance (%s)" % str(said))

	for row in [[27.0, 0.8], [25.0, 0.8], [22.0, 0.6], [12.0, 0.2], [9.0, 0.0], [4.0, 0.0]]:
		items._items[fire]["pos"] = shy_at + Vector3(float(row[0]), 0.0, 0.0)
		check(absf(traps.shy_factor(shy_trap, bird) - float(row[1])) < 0.01, "a campfire %.0f m away: %.0f%% an hour (%.2f)" % [float(row[0]), float(row[1]) * 5.0, traps.shy_factor(shy_trap, bird)])

	items._items.erase(fire)
	items._items.erase(shy_trap)

	# A snare on a rabbit run and a baited bird trap 44 m from it, set at 22:00 by the sleepers; every hour a sure catch.
	traps.cfg["away_per_hour"] = 1.0
	traps.kinds_cfg["bird_trap_set"]["away_per_hour"] = 1.0
	var s_at: Vector3 = Vector3(4.0, 10.0, 0.0)
	var b_at: Vector3 = Vector3(-40.0, 10.0, 0.0)
	var snare: int = lay(items, s_at, "snare_trap")
	items._items[snare]["struct"]["run"] = 1.0   # it sits on a rabbit run (noted while someone is near; no trails in this test)
	var trap: int = lay(items, b_at, "bird_trap_set")
	var unbaited: int = lay(items, Vector3(-40.0, 10.0, 80.0), "bird_trap_set")
	items._items[trap]["struct"]["bait"] = "seed_bundle"
	traps.tick(100.0)   # the sleepers lie beside them: their clocks stand at 22:00
	check(not items._items.has(int(items._items[snare]["struct"].get("catch", 0))), "nothing caught before the night")

	# The night skip: asleep, the night passes to dawn in steps.
	items._stance[1] = 3
	items._asleep[1] = {"rested": 0.0, "t": 0.0}
	items._night_sleepers = [1]
	items._night_left = 8.0 * 3600.0 / 24.0
	var frames: int = 0

	while items.night_skipping() and frames < 100:
		clock[0] += minf(items._night_left, items.NIGHT_SKIP_STEP_S) * 24.0
		items.night_skip_step()
		frames += 1

	check(not items._items.has(int(items._items[snare]["struct"].get("catch", 0))), "during the night nothing is rolled yet")
	items.night_skip_finish()

	# At dawn every trap has rolled its night (Dave: "all traps and such should do all their hourly checks once you check them").
	var st: Dictionary = items._items[snare]["struct"]
	check(items._items.has(int(st.get("catch", 0))), "at dawn the snare holds the night's catch")
	var bt: Dictionary = items._items[trap]["struct"]
	check(traps.holds(bt), "at dawn the baited bird trap holds the night's catch (a carcass, or a live chicken)")
	var goals: Dictionary = items._goal_state_of(1)
	check(not goals.is_empty() and int(goals["goal_counts"].get(items._goal_count_key("stick_catch", ""), 0)) >= 1, "the catch counts for the goal \"Catch a rabbit or bird in a stick trap\"")
	check(not bt.has("bait"), "the bird ate all the bait")
	check(not items._items.has(int(items._items[unbaited]["struct"].get("catch", 0))), "the bird trap with no bait caught nothing")
	check(absf(float(st.get("away_at", 0.0)) - clock[0]) < 3600.0, "the snare's clock now stands at dawn: the night is not rolled twice")

	# Awake beside it: a set bird trap still rolls each game hour (it keeps its own clock).
	items._items.erase(int(bt.get("catch", 0)))
	bt.erase("catch")
	bt.erase("live")
	bt["bait"] = "berries"
	bt["away_at"] = clock[0]
	items.report_position(1, b_at + Vector3(2.0, 0.0, 0.0))

	for n in 3:
		clock[0] += 1800.0
		traps.tick(100.0)

	check(traps.holds(bt), "a player standing by: after an hour and a half the bird trap has rolled and caught")

	# The Stick trap (Dave 1 Dec 2026: "a chance to catch fowl or rabbits"): about half its catches are rabbits, the rest pheasant or grouse.
	var far_trap: int = lay(items, Vector3(-400.0, 10.0, 400.0), "bird_trap_set")
	var got: Dictionary = {}

	for n in 200:
		var fst: Dictionary = items._items[far_trap]["struct"]
		items._items.erase(int(fst.get("catch", 0)))
		fst.erase("catch")
		fst.erase("live")
		fst["quiet"] = 0.0
		fst["bait"] = "seed_bundle"
		fst["away_at"] = clock[0] - 3600.0
		items._items[far_trap]["wear"] = 0

		if traps.check_away(far_trap) and traps.holds(fst):
			var sp: String = str(fst["live"]) if fst.has("live") else str(items._items[int(fst["catch"])]["struct"].get("species", ""))
			got[sp] = int(got.get(sp, 0)) + 1

	var all_n: int = 0

	for k in got:
		all_n += int(got[k])

	check(all_n > 150 and got.keys().all(func(k): return k in ["rabbit", "pheasant", "grouse", "chicken"]), "a stick trap catches only rabbits, pheasants, grouse and wild chickens (%s)" % str(got))
	check(absf(float(got.get("rabbit", 0)) / maxf(float(all_n), 1.0) - 0.5) < 0.15 and int(got.get("pheasant", 0)) + int(got.get("grouse", 0)) > 0 and int(got.get("chicken", 0)) > 0, "about half rabbits, half fowl, wild chickens among them (Dave 2 Dec 2026) (%s)" % str(got))

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

extends SceneTree

# Vitals and goals spread over frames (load test 23 Nov 2026, docs/design/SERVER_SCALE.md; the goals once a second since 25 Nov 2026): each player is looked at about 4 times a
# second with its own elapsed time, a share of the players each frame. The drains come out the same as the old all-at-once quarter-second
# tick, no frame looks at more than its share, and a long frame (tests' tick(1.0)) looks at everyone with the whole time. Vitals cut 1:
# the full look twice a second, breath and strain on every look.
#   godot --headless --path . --script res://src/worldgen/tools/test_vitals_spread.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

const PLAYERS := 8
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir: String):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.setup(ItemTableScript.load_default(), dir)

	for n in PLAYERS:
		items.peer_connected_hello(n + 1, "spreadkey%03d" % n)
		items._exertion[n + 1] = 0.25 * float(n % 4)   # different work: different drains

	return items


func _vitals(items, peer: int) -> Dictionary:
	return items._vitals.get(items._peer_key[peer], {})


func _init() -> void:
	# The old way: every player, a quarter second at a time.
	var old = make("user://test_vitals_spread_old")

	for n in 40:
		old._vitals_tick(0.25)

	# The spread way, at 60 frames a second for the same 10 s.
	var spread = make("user://test_vitals_spread_new")
	var looks: Dictionary = {}
	var most_in_a_frame: int = 0

	for _frame in 600:
		spread._vitals_spread(1.0 / 60.0)
		var this_frame: int = 0

		for peer in spread._vit_spent:
			if float(spread._vit_spent[peer]) == 0.0:   # every other player's time grew by the frame
				looks[peer] = int(looks.get(peer, 0)) + 1
				this_frame += 1

		most_in_a_frame = maxi(most_in_a_frame, this_frame)

	check(most_in_a_frame <= int(ceil(float(PLAYERS) / 15.0)) + 1, "a frame looks at a share of the players, not all (%d of %d)" % [most_in_a_frame, PLAYERS])
	var fewest: int = 1 << 30
	var most: int = 0

	for peer in looks:
		fewest = mini(fewest, int(looks[peer]))
		most = maxi(most, int(looks[peer]))

	check(looks.size() == PLAYERS and fewest >= 38 and most <= 41, "each player about 4 times a second (%d to %d looks in 10 s)" % [fewest, most])
	var worst_fed: float = 0.0
	var worst_wet: float = 0.0

	for n in PLAYERS:
		var a: Dictionary = _vitals(old, n + 1)
		var b: Dictionary = _vitals(spread, n + 1)
		worst_fed = maxf(worst_fed, absf(float(a["fed"]) - float(b["fed"])))   # at most a quarter second not yet drained
		worst_wet = maxf(worst_wet, absf(float(a["wet"]) - float(b["wet"])))

	check(worst_fed < 2.0 and worst_wet < 2.0, "the drains match the all-at-once tick within a quarter second's worth (fed %.3f kcal, wet %.3f ml apart)" % [worst_fed, worst_wet])

	# Vitals cut 1: the full look about twice a second, breath and strain every look. Against a server that does the full look every time
	# (vitals_full_s = SLOW_TICK_S), the drains end within half a second's worth and the breath under water is the same.
	var every = make("user://test_vitals_spread_every")
	every.vitals_full_s = ItemsScript.SLOW_TICK_S
	var half = make("user://test_vitals_spread_half")
	every._head_under[1] = true
	half._head_under[1] = true
	var fulls: Dictionary = {}
	var lights: Dictionary = {}

	for _frame in 600:
		every._vitals_spread(1.0 / 60.0)
		half._vitals_spread(1.0 / 60.0)

		for peer in half._vit_spent:
			if float(half._vit_spent[peer]) == 0.0:   # looked at this frame
				if half._vit_full.has(peer):
					lights[peer] = int(lights.get(peer, 0)) + 1
				else:
					fulls[peer] = int(fulls.get(peer, 0)) + 1

	var fewest_full: int = 1 << 30
	var most_full: int = 0
	var fewest_light: int = 1 << 30

	for n in PLAYERS:
		fewest_full = mini(fewest_full, int(fulls.get(n + 1, 0)))
		most_full = maxi(most_full, int(fulls.get(n + 1, 0)))
		fewest_light = mini(fewest_light, int(lights.get(n + 1, 0)))

	check(fewest_full >= 18 and most_full <= 22 and fewest_light >= 18, "the full look about twice a second, a light look between (%d to %d full, at least %d light in 10 s)" % [fewest_full, most_full, fewest_light])
	var worst_half: float = 0.0

	for n in PLAYERS:
		worst_half = maxf(worst_half, absf(float(_vitals(every, n + 1)["fed"]) - float(_vitals(half, n + 1)["fed"])))
		worst_half = maxf(worst_half, absf(float(_vitals(every, n + 1)["wet"]) - float(_vitals(half, n + 1)["wet"])))

	check(worst_half < 1.0, "the drains of the twice-a-second look match the every-look one within half a second's worth (%.3f apart)" % worst_half)
	var air_every: float = float(every._breath.get(1, -1.0))
	var air_half: float = float(half._breath.get(1, -1.0))
	check(air_half > 0.0 and is_equal_approx(air_every, air_half), "breath under water drains on every look, the same as before (%.2f and %.2f s left)" % [air_every, air_half])

	# A long frame looks at everyone with the whole time, as the slow tick did.
	var long = make("user://test_vitals_spread_long")
	var long_old = make("user://test_vitals_spread_long_old")
	long._vitals_spread(1.0)
	long_old._vitals_tick(1.0)
	var same: bool = true

	for n in PLAYERS:
		same = same and is_equal_approx(float(_vitals(long, n + 1)["fed"]), float(_vitals(long_old, n + 1)["fed"])) and float(long._vit_spent[n + 1]) == 0.0

	check(same, "one 1 s frame: every player looked at once with the whole second, the same as the old tick")

	# Someone who leaves is dropped from the turn.
	long.peer_left(3)
	long._vitals_spread(0.25)
	check(not long._vit_spent.has(3), "a player who left is dropped from the vitals turn")

	# The goals: a share each frame, every player once a second (GOAL_POLL_S; coordinator 25 Nov 2026, the events check their own goals).
	var goals = make("user://test_vitals_spread_goals")

	var goal_looks: Dictionary = {}
	var real_check: Callable = func(peer: int) -> void: goal_looks[peer] = int(goal_looks.get(peer, 0)) + 1
	goals.goal_check_seen = real_check

	for _frame in 240:
		goals._goals_spread(1.0 / 60.0)

	var fewest_goals: int = 1 << 30

	for n in PLAYERS:
		fewest_goals = mini(fewest_goals, int(goal_looks.get(n + 1, 0)))

	var most_goals: int = 0

	for n in PLAYERS:
		most_goals = maxi(most_goals, int(goal_looks.get(n + 1, 0)))

	check(goal_looks.size() == PLAYERS and fewest_goals >= 3 and most_goals <= 5, "every player's goals looked at about once a second (%d to %d in 4 s)" % [fewest_goals, most_goals])

	# Someone who joins mid-run joins the vitals turn from then on.
	spread.peer_connected_hello(PLAYERS + 1, "spreadkeylate")
	spread._vitals_spread(1.0 / 60.0)
	check(spread._vit_spent.has(PLAYERS + 1), "a player who joins mid-run is in the vitals turn")

	var real_owed: float = goals._goal_owed

	check(goals._goal_turn >= 0 and goals._goal_turn <= PLAYERS, "the goals turn stays within the players")
	check(real_owed < 1.0, "no goal looks left owed past a frame (%.2f)" % real_owed)

	for dir in ["old", "new", "long", "long_old", "goals", "every", "half"]:
		var path: String = "user://test_vitals_spread_" + dir

		for file in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path + "/" + file)

	print("vitals spread: %d failures" % failures)
	quit(1 if failures > 0 else 0)

extends SceneTree

# Horse wind (G1 riding 2, fun-stuff/G1_RIDING_2_PLAN.md rules 1-6, 19-20; taming.json ride.wind; protocol 200). A ridden horse that
# canters loses its wind in 180 s (a donkey in 360 s); the rider is told once when it tires, and at 0 it is blown: ride_wind(false) and the
# client's pace gives the walk. Standing it gets its wind back (at 30: ride_wind(true)); a hungry one has at most 50; not ridden it rests.
# Blown and standing it is drawn head low (HUNCH). Riding in the saddle that covers ground practises Riding, and the Riding factor lowers
# the canter's cost.
#   godot --headless --path . --script res://src/worldgen/tools/test_riding_wind.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const RideRules := preload("res://src/shared/ride_rules.gd")
const DIR := "user://test_riding_wind"
const KEY := "wind-key-00000001"
const GROUND := 10.0

var passes: int = 0
var failures: int = 0
var said: Array = []
var wind_sent: Array = []
var ms: Array = [1000000]


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return GROUND
	items.game_seconds = func(): return 10.0 * 3600.0 + 50.0 * 86400.0
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, KEY)
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return GROUND
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return []
	a.setup()
	a.traits = false
	a.hour_now = func(): return 12.0
	items.taming.animals = a
	a.taming = items.taming
	var taming = items.taming
	taming.send_ride_wind = func(_p: int, ok: bool) -> void: wind_sent.append(ok)
	taming.clock_ms = func() -> int: return int(ms[0])
	var at: Vector3 = Vector3(100.0, GROUND, 100.0)
	items.report_position(1, at + Vector3(0.0, 0.9, 0.0))
	var result: String = taming.admin_ride(1, at, "horse")
	var aid: int = int(taming.rider_of.get(1, 0))
	check(aid != 0 and a.animals.has(aid), "the test horse is ridden (%s)" % result)

	if aid == 0:
		_done()
		return

	var horse: Dictionary = a.animals[aid]
	check(wind_sent == [true], "every mount sends the wind state (%s)" % str(wind_sent))
	var level_ok: bool = absf(float(items.skill_factor(1, "ride")) - 1.0) < 0.05
	check(level_ok, "a new rider's Riding factor is about 1 (%.3f)" % float(items.skill_factor(1, "ride")))

	# Canter: 11 m a second. Blown after about 180 s, told once at 20 first.
	var x: float = at.x
	var seconds: int = 0
	var p_start: float = _practice(items)
	var p_20: float = p_start

	while not bool(horse.get("blown", false)) and seconds < 400:
		x += 11.0
		_move(items, horse, Vector3(x, GROUND, at.z))
		_tick(taming)
		seconds += 1

		if seconds == 19:
			p_20 = _practice(items)

		if seconds == 20:
			check(_practice(items) > p_20, "20 s of riding that covers ground practises Riding (%.3f -> %.3f)" % [p_20, _practice(items)])

	var tired: int = said.filter(func(t): return t == "Your horse is tiring.").size()
	check(seconds >= 175 and seconds <= 185, "a cantering horse is blown after about 180 s (%d s)" % seconds)
	check(tired == 1 and said.has("Your horse is blown. It can only walk."), "the rider is told once that it tires, then that it is blown (%s)" % str(said))
	check(wind_sent.back() == false, "blown: ride_wind(false)")
	check(taming.rider_of.has(1), "a blown horse does not throw its rider")
	var km: int = _km(items)
	check(km == int(float(seconds) * 11.0 / 1000.0), "ride_km fires once a whole km (%d for %.0f m)" % [km, float(seconds) * 11.0])
	var ridden_m: float = float(km) * 1000.0 + float(horse.get("km_m", 0.0))
	x += 5000.0   # an admin move or a lag catch-up: a jump never counts as km ridden
	_move(items, horse, Vector3(x, GROUND, at.z))
	_tick(taming)
	var jump_m: float = float(_km(items)) * 1000.0 + float(horse.get("km_m", 0.0)) - ridden_m
	check(jump_m <= 11.0 * 1.5 + 0.1, "a 5 km jump in one second counts at most 1.5 x canter pace (%.1f m)" % jump_m)
	horse["moved_ms"] = Time.get_ticks_msec()
	check(a._wire_state_now(horse) == a.GRAZE, "blown but walking: drawn walking")

	# The client side: while blown, Shift gives the walk.
	RideRules.blown = true
	check(is_equal_approx(RideRules.pace("horse", 1.0, true), 4.0), "RideRules: a blown horse only walks")
	RideRules.blown = false
	check(is_equal_approx(RideRules.pace("horse", 1.0, true), 11.0), "RideRules: with its wind it canters")

	# Standing: head low, its wind back at 30 (15 s at 2 a second).
	horse["moved_ms"] = Time.get_ticks_msec() - 1000   # last moved a second ago (the wire reads real time)
	check(a._wire_state_now(horse) == a.HUNCH, "blown and standing, it stands head low (HUNCH)")
	var rest: int = 0

	while bool(horse.get("blown", false)) and rest < 60:
		_tick(taming)
		rest += 1

	check(rest >= 14 and rest <= 16 and wind_sent.back() == true and said.has("Your horse has its wind back."), "standing, it has its wind back in about 15 s (%d s)" % rest)

	# Hungry: at most 50.
	horse["wind"] = 90.0
	var bowl: int = int(horse["tame_bowl"])
	taming.state(bowl)["tame"]["horse"]["fed_day"] = -5
	var fed_box = items._chests[int(items._items[bowl]["struct"]["uid"])]

	for i in fed_box.numbers.size():
		fed_box.numbers[i] = 0
		fed_box.counts[i] = 0

	_tick(taming)
	check(taming.hungry(horse) and float(horse["wind"]) <= 50.0, "a hungry horse has at most 50 wind (%.1f)" % float(horse["wind"]))
	taming.state(bowl)["tame"]["horse"]["fed_day"] = taming._today()

	# Not ridden, it rests: off at 10, back on after 20 s (2 a second) has 50.
	horse["wind"] = 10.0
	taming.dismount(1, "")
	ms[0] += 20000   # 20 s off the horse
	_move(items, horse, horse["pos"])
	taming._ride_act(1, horse, taming.state(bowl)["tame"]["horse"], "It", "mount")
	check(absf(float(horse["wind"]) - 50.0) < 1.0, "not ridden, it rests (%.1f after 20 s)" % float(horse["wind"]))


	# The skill factor lowers the cost: with factor 1.5 a canter second costs 2/3 as much.
	items.skill_level = func(_p, _s): return 1.5
	horse["wind"] = 100.0
	horse.erase("blown")
	x += 11.0
	_move(items, horse, Vector3(x, GROUND, at.z))
	_tick(taming)
	check(absf(float(horse["wind"]) - (100.0 - 100.0 / 180.0 / 1.5)) < 0.01, "a Riding factor of 1.5 makes a canter second cost 2/3 (%.4f)" % float(horse["wind"]))
	items.skill_level = Callable()

	# G1 riding 2 S2: the saddle changes the canter's cost: a Traveller's saddle x0.75, a War saddle x1.15.
	for row in [["travellers_saddle", 0.75], ["war_saddle", 1.15]]:
		horse["saddle_kind"] = row[0]
		horse["wind"] = 100.0
		x += 11.0
		_move(items, horse, Vector3(x, GROUND, at.z))
		_tick(taming)
		check(absf(float(horse["wind"]) - (100.0 - 100.0 / 180.0 * float(row[1]))) < 0.01, "a %s makes a canter second cost x%.2f (%.4f)" % [row[0], float(row[1]), float(horse["wind"])])

	horse.erase("saddle_kind")

	# A donkey lasts 360 s.
	taming.dismount(1, "")
	var dat: Vector3 = Vector3(400.0, GROUND, 400.0)
	items.report_position(1, dat + Vector3(0.0, 0.9, 0.0))
	items.peer_connected_hello(2, "wind-key-00000002")
	items.report_position(2, dat + Vector3(0.0, 0.9, 0.0))
	taming.admin_ride(2, dat, "donkey")
	var did: int = int(taming.rider_of.get(2, 0))
	var donkey: Dictionary = a.animals.get(did, {})
	var dx: float = dat.x
	var dsec: int = 0

	# Riding practice for a new rider: 21 s standing in the saddle gives none; riding on gives some.
	for i in 21:
		items._last_practice.clear()
		_tick(taming)

	check(_practice(items, "wind-key-00000002") == 0.0, "standing in the saddle is no Riding practice")

	while not donkey.is_empty() and not bool(donkey.get("blown", false)) and dsec < 600:
		dx += 7.0
		items.report_position(2, Vector3(dx, GROUND + 0.9, dat.z))
		donkey["pos"] = Vector3(dx, GROUND, dat.z)
		_tick(taming)
		dsec += 1

	check(_practice(items, "wind-key-00000002") > 0.0, "riding on is Riding practice (%.3f)" % _practice(items, "wind-key-00000002"))
	check(dsec >= 355 and dsec <= 365 and said.has("Your donkey is blown. It can only walk."), "a cantering donkey is blown after about 360 s (%d s)" % dsec)
	_done()


# One rider check, a second on.
func _tick(taming) -> void:
	ms[0] += 1000
	taming._check_riders()


# The rider and the animal one second on: the player's reported spot (the body's middle) and the animal under it.
func _move(items, animal: Dictionary, to: Vector3) -> void:
	items.report_position(1, to + Vector3(0.0, 0.9, 0.0))
	animal["pos"] = to
	animal["moving"] = true


func _practice(items, key: String = KEY) -> float:
	var rows: Dictionary = items._characters.get(key, {}).get("skills", {})
	var row = rows.get("riding", {})
	return float(row.get("p", 0.0)) if row is Dictionary else 0.0


func _km(items) -> int:
	return int(items._characters.get(KEY, {}).get("goal_counts", {}).get("event:ride_km", 0))


func _done() -> void:
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

extends SceneTree

# Bow shooting (ACT_SHOOT, data/items/bow.json): draw power, ammo, pace, flight to a stub animal, the ground, retrievable and breaking arrows, water, forged draw time.
# The Fire arrow (Part C plan 6, bow.json fire_arrow): lit from a flame within 3 m, more damage and noise, burnt up, lights a laid fire or torch post.
# The aim (Dave 10 Nov 2026, BowAim, bow.json "aim"): steady time, wobble, the vital-zone pull, the server's spread and the damage by bow skill, the loaded arrow, fibre arrows.
#   godot --headless --path . --script res://src/worldgen/tools/test_bow.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const BowScript := preload("res://src/stream/server_bow.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const BowAim := preload("res://src/shared/bow_aim.gd")

var passes: int = 0
var failures: int = 0
var said: Array = []
var hits: Array = []
var lags: Array = []
var alarms: Array = []
var deer_at: Vector3 = Vector3(0.0, 10.0, -20.0)


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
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
	items.send_notice = func(_p, text): said.append(text)
	items.ground_height = func(_x, _z): return 10.0
	items.hit_animal_path = func(_peer, from, to, amount, lag) -> Dictionary:
		var seg: Vector3 = to - from
		var t: float = clampf((deer_at + Vector3(0.0, 0.5, 0.0) - from).dot(seg) / maxf(seg.length_squared(), 0.000001), 0.0, 1.0)

		if (from + seg * t).distance_to(deer_at + Vector3(0.0, 0.5, 0.0)) <= 0.6:
			hits.append(amount)
			lags.append(lag)
			return {"at": deer_at}

		return {}
	items.animal_alarm = func(point, radius): alarms.append([point, radius])
	items.setup(ItemTableScript.load_default(), dir)
	items._bow = BowScript.new()
	items._bow.cfg["aim"]["spread_deg"] = [[0, 0.0]]      # the flight checks aim true; the spread has its own checks (aim_checks)
	items.peer_connected_hello(1, "bow-key-00000001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


func shoot(items, slot: int, draw_ms: int, dir: Vector3, loaded: int = 0) -> void:
	items._last_shot.clear()
	items.action(1, Net.ACT_SHOOT, slot, draw_ms, loaded, dir)


func fly(items, seconds: float) -> void:
	for n in int(seconds * 20.0):
		items._arrow_fly(0.05)


func arrows(items, id: String) -> int:
	return items.inventory_of(1).count_of(items.table.number_of(id))


func _init() -> void:
	var bow = BowScript.new()
	check(bow.power(0) == bow.cfg["weak_power"] and bow.power(299) == bow.cfg["weak_power"], "a draw under the minimum is a weak shot")
	check(is_equal_approx(bow.power(300), bow.cfg["min_power"]) and is_equal_approx(bow.power(1200), 1.0), "power runs from min_power at the minimum draw to 1 at the full draw")
	check(bow.power(999999) == 1.0 and bow.clamp_draw(-50) == 0, "a forged draw time is clamped")
	check(bow.lost_chance("stone", false, false) < bow.lost_chance("wood", false, false), "stone tips break less than wood")
	check(bow.lost_chance("stone", true, false) > bow.lost_chance("stone", false, false), "an arrow that hit an animal breaks more")
	check(bow.lost_chance("stone", false, true) >= bow.cfg["water_loss"], "water loses half the arrows or more")

	var items = make("user://test_bow")
	var bow_no: int = items.table.number_of("wooden_bow")
	check(bow_no != 0 and items.table.number_of("stone_arrow") != 0, "the bow and arrow items exist")
	items.action(1, Net.ACT_ADMIN_GIVE, bow_no, 0, 1, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(bow_no)

	# No arrows: nothing flies, the player is told.
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	check(items._arrows.is_empty() and said.has(items._bow.cfg["say_no_ammo"]), "no arrows, no shot")

	# A full draw at a deer 20 m away, level: the arc falls about a metre by then, from eye height onto the chest. It hits and hurts.
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 5, Vector3.ZERO)
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	check(items._arrows.size() == 1 and arrows(items, "stone_arrow") == 4, "a shot takes one arrow from the pack")
	check(alarms.size() == 1 and float(alarms[0][1]) == float(items._bow.cfg["noise_m"]), "the shot is heard within the noise radius")
	fly(items, 2.0)
	check(items._arrows.is_empty() and hits.size() == 1, "the arrow ends its flight on the deer")
	check(alarms.size() == 1, "a hit sends no landing alarm (the deer reacts to the hit)")
	check(absf(float(hits[0]) - 8.0) < 0.5, "a full draw does the stone arrow's damage (%.1f)" % float(hits[0] if hits.size() > 0 else 0.0))

	# Fair arrows (ACT_SEEN, docs/design/ANIMAL_NETCODE.md "Fair hits"): the server ms the archer's screen showed the animals at, sent just
	# before the shot, goes with the arrow as how far behind it was, to every step's hit test; the next shot without one is judged now.
	hits.clear()
	lags.clear()
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 2, Vector3.ZERO)   # the two shots here: the counts below stay as they were
	var seen_now: int = Time.get_ticks_msec()
	items.action(1, Net.ACT_SEEN, 0, seen_now - 200, 0, Vector3.ZERO)
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	var lag: Array = items._arrows[0].get("lag", []) if items._arrows.size() == 1 else []
	check(lag.size() == 2 and int(lag[0]) >= 200 and int(lag[0]) < 2000 and int(lag[1]) == -1 and not items.shot_seen.has(1), "the shot keeps how far behind the archer saw the animals, and takes it (%s)" % str(lag))
	fly(items, 2.0)
	check(hits.size() == 1 and lags.size() == 1 and (lags[0] as Array) == lag, "every step of its flight is judged with it (%s)" % str(lags))
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	fly(items, 2.0)
	check(hits.size() == 2 and (lags[1] as Array).is_empty(), "a shot with no ACT_SEEN before it is judged now")

	# A short draw falls short and lands on the ground, and can be picked up again.
	hits.clear()
	deer_at = Vector3(0.0, 10.0, -60.0)
	shoot(items, slot, 100, Vector3(0.0, -0.15, -1.0))
	check(said.has(items._bow.cfg["say_weak"]), "a weak draw is told")
	fly(items, 6.0)
	check(items._arrows.is_empty() and hits.is_empty(), "a weak shot does not reach a deer 60 m away")
	var landed_at: Vector3 = alarms[alarms.size() - 1][0] if not alarms.is_empty() else Vector3.INF
	check(not alarms.is_empty() and float(alarms[alarms.size() - 1][1]) == float(items._bow.cfg["land_alarm_m"]) and landed_at.z < -1.0 and landed_at.z > -60.0, "a miss startles the animals within land_alarm_m of where it came down (%s)" % str(alarms))

	# Pace: a second press inside the pace does nothing.
	items._last_shot.clear()
	var shot_t0: int = Time.get_ticks_msec()
	items.action(1, Net.ACT_SHOOT, slot, 1200, 0, Vector3(0.0, 0.2, -1.0))
	var in_air: int = items._arrows.size()
	check(int(items._last_shot.get(1, -1)) >= shot_t0, "the first request starts the pace")
	items._last_shot[1] = Time.get_ticks_msec()   # pin the clock: no time has passed since it (a loaded test PC can take longer than the pace between two lines)
	items.action(1, Net.ACT_SHOOT, slot, 1200, 0, Vector3(0.0, 0.2, -1.0))
	check(items._arrows.size() == in_air, "a second shot inside the pace is ignored")
	fly(items, 8.0)

	deer_at = Vector3(0.0, -500.0, 0.0)      # out of the way of the rest

	# Landing: over many shots the survivors lie on the ground as the data says (stone: lost 35 percent).
	var total: int = 400
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 1, Vector3.ZERO)
	var landed: int = 0

	for n in total:
		items.inventory_of(1).add(items.table.number_of("stone_arrow"), 1)
		shoot(items, slot, 1200, Vector3(0.0, 0.3, -1.0))
		fly(items, 8.0)

	for id in items._items:
		if int(items._items[id].get("number", 0)) == items.table.number_of("stone_arrow"):
			landed += int(items._items[id].get("count", 1))

	var share: float = float(landed) / float(total + 2)
	check(share > 0.45 and share < 0.85, "about 65 percent of stone arrows survive a landing on the ground (%.2f)" % share)

	# Range cap: a very high shot comes down within range_m of flight, never loops forever.
	shoot(items, slot, 1200, Vector3(0.0, 1.0, -0.01))
	fly(items, 30.0)
	check(items._arrows.is_empty(), "every arrow ends its flight")

	# Water: arrows landing in water are lost half the time or more, so fewer lie on the bottom than on dry ground.
	items.water_depth_at = func(_p): return 1.0
	var stone: int = items.table.number_of("stone_arrow")
	var world_before: int = 0
	var wet_kept: int = 0
	var wet_shots: int = 300

	for id in items._items:
		world_before += int(items._items[id].get("count", 1)) if int(items._items[id].get("number", 0)) == stone else 0

	for n in wet_shots:
		items.inventory_of(1).add(stone, 1)
		shoot(items, slot, 1200, Vector3(0.0, 0.3, -1.0))
		fly(items, 8.0)

	for id in items._items:
		wet_kept += int(items._items[id].get("count", 1)) if int(items._items[id].get("number", 0)) == stone else 0

	wet_kept -= world_before
	check(wet_kept < int(float(wet_shots) * 0.6), "water loses half of the stone arrows or more (%d of %d kept)" % [wet_kept, wet_shots])

	# A broken bow does not shoot.
	items.water_depth_at = Callable()
	items.inventory_of(1).wear[slot] = 100000
	var count_before: int = items._arrows.size()
	items.inventory_of(1).add(items.table.number_of("stone_arrow"), 1)
	shoot(items, slot, 1200, Vector3(0.0, 0.1, -1.0))
	check(items._arrows.size() == count_before, "a broken bow does not shoot")
	aim_checks()
	loaded_checks()
	tree_checks()
	fire_checks()
	wall_checks()
	# A player who leaves takes their seen times with them (protocol 155 and ACT_SEEN).
	items.action(1, Net.ACT_SEEN, 0, Time.get_ticks_msec(), 0, Vector3.ZERO)
	items.strike_seen[1] = [Time.get_ticks_msec(), 0]
	items.peer_left(1)
	check(not items.shot_seen.has(1) and not items.strike_seen.has(1), "a player who leaves is forgotten")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


# BowAim: the numbers of the aim by bow skill (0..100), from bow.json.
func aim_checks() -> void:
	var cfg: Dictionary = BowAim.load_config()
	check(cfg.has("aim"), "bow.json has the aim numbers")
	check(is_equal_approx(BowAim.curve([[0, 2.0], [100, 4.0]], 50.0), 3.0) and BowAim.curve([[0, 2.0], [100, 4.0]], -5.0) == 2.0 and BowAim.curve([[0, 2.0], [100, 4.0]], 500.0) == 4.0, "a curve runs straight between its points and holds at the ends")
	check(is_equal_approx(BowAim.steady_s(cfg, 0.0), 2.0), "no skill: two seconds of steady aim (Dave)")
	check(BowAim.steady_s(cfg, 100.0) > BowAim.steady_s(cfg, 0.0), "skill holds the aim steady longer")
	check(BowAim.wobble_deg(cfg, 0.0, 1.9) == 0.0 and BowAim.wobble_deg(cfg, 0.0, 3.0) > 0.0, "no sway inside the steady time, sway after it")
	check(BowAim.wobble_deg(cfg, 0.0, 4.0) > BowAim.wobble_deg(cfg, 0.0, 3.0), "the sway grows the longer the bow is held")
	check(BowAim.wobble_deg(cfg, 0.0, 600.0) <= float(cfg["aim"]["wobble_max_deg"]) + 0.0001, "the sway stops growing at wobble_max_deg")
	check(BowAim.wobble_deg(cfg, 100.0, 7.0) < BowAim.wobble_deg(cfg, 0.0, 7.0), "skill sways less")
	check(BowAim.damage_mult(cfg, 0.0) == 1.0 and BowAim.damage_mult(cfg, 100.0) > 1.0, "skill raises the damage, none leaves it as the arrow's")
	var bow = BowScript.new()
	check(bow.damage(8.0, 1.0, 100.0) > bow.damage(8.0, 1.0, 0.0), "the server's damage takes the skill multiplier")

	# Each bow its own power and range (bow.json "bows"; Jamie #933): the longbow's arrow is faster, hits harder and flies further than the
	# wooden bow's; a bow with no row shoots like the wooden bow.
	check(is_equal_approx(bow.speed(1.0, "wooden_longbow"), 1.2 * bow.speed(1.0, "wooden_bow")) and is_equal_approx(bow.speed(1.0, "wooden_bow"), float(cfg["speed_max"])), "a longbow's arrow leaves 1.2 times as fast (%.0f m/s)" % bow.speed(1.0, "wooden_longbow"))
	check(bow.damage(8.0, 1.0, 0.0, "wooden_longbow") > bow.damage(8.0, 1.0, 0.0, "wooden_bow") and is_equal_approx(bow.damage(8.0, 1.0, 0.0, "wooden_bow"), bow.damage(8.0, 1.0, 0.0)), "and hits harder")
	check(bow.range_m("wooden_longbow") > bow.range_m("wooden_bow") and is_equal_approx(bow.range_m("no_such_bow"), float(cfg["range_m"])), "and flies further (%.0f m); a bow with no row is the wooden bow" % bow.range_m("wooden_longbow"))
	check(is_equal_approx(BowAim.bow_speed_max(cfg, "wooden_longbow"), bow.speed(1.0, "wooden_longbow")), "the client's flight uses the same speed as the server's")

	# The pull: none at no skill; with skill a zone near the aim draws it, a zone far off does not.
	var eye: Vector3 = Vector3.ZERO
	var points: Array = BowAim.zone_points(cfg, Vector3(0.0, -1.5, -30.0), 0.0)
	check(points.size() == 2, "a deer has its head and heart zones")
	var off: Vector3 = (points[1] - eye).normalized().rotated(Vector3.UP, deg_to_rad(2.0))
	check(BowAim.assist(cfg, 0.0, eye, off, points) == off, "no skill: no pull toward a vital zone")
	var pulled: Vector3 = BowAim.assist(cfg, 100.0, eye, off, points)
	check(pulled.angle_to(points[1] - eye) < off.angle_to(points[1] - eye), "skill pulls the aim toward the nearest vital zone")
	var far: Vector3 = (points[1] - eye).normalized().rotated(Vector3.UP, deg_to_rad(20.0))
	check(BowAim.assist(cfg, 100.0, eye, far, points) == far, "a zone outside the pull cone does not pull")

	# The spread: no skill turns a shot up to spread_deg, never more; full skill much less.
	var widest: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var forward: Vector3 = Vector3(0.0, 0.1, -1.0).normalized()

	for n in 500:
		widest = maxf(widest, rad_to_deg(BowAim.spread(forward, BowAim.spread_deg(cfg, 0.0), rng.randf(), rng.randf()).angle_to(forward)))   # luck-exempt: test draws

	check(widest <= BowAim.spread_deg(cfg, 0.0) + 0.001 and widest > BowAim.spread_deg(cfg, 0.0) * 0.8, "no skill: shots turn at random up to spread_deg (%.2f)" % widest)
	check(BowAim.spread_deg(cfg, 100.0) < BowAim.spread_deg(cfg, 0.0) * 0.2, "skill narrows the spread")
	check(BowAim.spread(forward, 0.0, 1.0, 0.5).is_equal_approx(forward), "no spread: the shot goes where it was aimed")


# A built wall on the way stops the arrow at its foot and no deer behind it is hit; a low fence does not stop it (animals audit 2-3).
func wall_checks() -> void:
	var items = make("user://test_bow_wall")
	var bow_no: int = items.table.number_of("wooden_bow")
	items.action(1, Net.ACT_ADMIN_GIVE, bow_no, 0, 1, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(bow_no)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 3, Vector3.ZERO)
	deer_at = Vector3(0.0, 10.0, -20.0)
	hits.clear()
	items._items[900001] = {"number": 0, "count": 1, "pos": Vector3(0.0, 10.0, -10.0), "struct": {"kind": "wall_section", "yaw": 0.0}}
	items._grid.add(900001, "wall_section", 0.0, -10.0, 0.0, 4.0, 0.25)
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	fly(items, 2.0)
	var lying: Array = items._items.values().filter(func(it): return int(it.get("number", 0)) == items.table.number_of("stone_arrow"))
	check(items._arrows.is_empty() and hits.is_empty(), "a wall between: the deer behind it is not hit (%d hits)" % hits.size())
	check(lying.all(func(it): return float(it["pos"].z) > -10.0 and absf(float(it["pos"].y) - 10.0) < 0.01), "the arrow (if not broken) lies at the wall's foot on the shooter's side")
	items._items.erase(900001)
	items._items[900002] = {"number": 0, "count": 1, "pos": Vector3(0.0, 10.0, -10.0), "struct": {"kind": "wood_fence", "yaw": 0.0}}
	items._grid.add(900002, "wood_fence", 0.0, -10.0, 0.0, 4.0, 0.25)
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	fly(items, 2.0)
	check(hits.size() == 1, "a low fence: the arrow flies over it onto the deer (%d hits)" % hits.size())
	items._items.erase(900002)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 4, Vector3.ZERO)
	var fresh_id: int = 900010

	for row in [["rustic_door", 1.2, 0.1, "a shut door (0.1 m deep)", 10.0], ["log_palisade", 4.0, 0.4, "a palisade", 10.0], ["rustic_barn_door", 4.0, 0.1, "a shut barn door, shot about 3 m over its base", 8.5]]:   # reviews 3-4 of #2887: no height_m on these rows
		hits.clear()
		fresh_id += 1
		items._items[fresh_id] = {"number": 0, "count": 1, "pos": Vector3(0.0, row[4], -10.0), "struct": {"kind": row[0], "yaw": 0.0}}
		items._grid.add(fresh_id, row[0], 0.0, -10.0, 0.0, row[1], row[2])
		shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
		fly(items, 2.0)
		check(items._arrows.is_empty() and hits.is_empty(), "%s stops the arrow (%d hits)" % [row[3], hits.size()])
		items._items.erase(fresh_id)

	var spear: int = items.table.number_of("wooden_spear")

	if spear != 0 and float(items.table.entry("wooden_spear").get("throw_damage", 0.0)) > 0.0:
		hits.clear()
		deer_at = Vector3(0.0, 10.0, -6.0)   # a throw's range
		items._items.erase(900002)
		items._items[900003] = {"number": 0, "count": 1, "pos": Vector3(0.0, 10.0, -3.0), "struct": {"kind": "wall_section", "yaw": 0.0}}
		items._grid.add(900003, "wall_section", 0.0, -3.0, 0.0, 4.0, 0.25)
		items.action(1, Net.ACT_ADMIN_GIVE, spear, 0, 1, Vector3.ZERO)
		items._last_throw.clear()
		items.action(1, Net.ACT_THROW, items.inventory_of(1).numbers.find(spear), 0, 0, Vector3(0.0, -0.15, -1.0))
		var thrown: bool = not items._flights.is_empty()

		for n in 60:
			items._fly(0.05)

		check(thrown and hits.is_empty() and items._flights.is_empty(), "a thrown spear stops at the wall too (thrown %s, %d hits)" % [str(thrown), hits.size()])
		items._items.erase(900003)
		var lying_spear: Array = items._items.keys().filter(func(k): return int(items._items[k].get("number", 0)) == spear)

		for k in lying_spear:
			items._items.erase(k)

		items.action(1, Net.ACT_ADMIN_GIVE, spear, 0, 1, Vector3.ZERO)
		items._last_throw.clear()
		items.action(1, Net.ACT_THROW, items.inventory_of(1).numbers.find(spear), 0, 0, Vector3(0.0, -0.15, -1.0))

		for n in 60:
			items._fly(0.05)

		check(hits.size() == 1, "with no wall the same throw hits the deer (%d hits)" % hits.size())

		# Review 5 of #2887: a spear thrown at a wall from a foundation drops on the foundation, not on the ground under it.
		var slab: int = items.dev_place("wood_foundation@0,-2,0")
		var top: float = items._floor_top_below(Vector3(0.0, 20.0, -2.0), [], false)
		items._items[900004] = {"number": 0, "count": 1, "pos": Vector3(0.0, top, -3.0), "struct": {"kind": "wall_section", "yaw": 0.0}}
		items._grid.add(900004, "wall_section", 0.0, -3.0, 0.0, 4.0, 0.25)
		items.report_position(1, Vector3(0.0, top, -1.0))

		for k in items._items.keys().filter(func(k): return int(items._items[k].get("number", 0)) == spear):
			items._items.erase(k)

		items.action(1, Net.ACT_ADMIN_GIVE, spear, 0, 1, Vector3.ZERO)
		items._last_throw.clear()
		items.action(1, Net.ACT_THROW, items.inventory_of(1).numbers.find(spear), 0, 0, Vector3(0.0, -0.15, -1.0))

		for n in 60:
			items._fly(0.05)

		var on_floor: Array = items._items.values().filter(func(it): return int(it.get("number", 0)) == spear)
		check(slab != 0 and top > 10.05 and on_floor.size() == 1 and absf(float(on_floor[0]["pos"].y) - top) < 0.05, "a spear thrown at a wall from a foundation lies on it (top %.2f, at %s)" % [top, str(on_floor[0]["pos"]) if on_floor.size() == 1 else "none"])
		items._items.erase(900004)
		items.report_position(1, Vector3(0.0, 10.0, 0.0))
		deer_at = Vector3(0.0, -500.0, 0.0)


# The loaded arrow is shot first; fibre arrows (the only arrow made without feathers) are ammo.
func loaded_checks() -> void:
	var items = make("user://test_bow_loaded")
	var bow_no: int = items.table.number_of("wooden_bow")
	items.action(1, Net.ACT_ADMIN_GIVE, bow_no, 0, 1, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(bow_no)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("fibre_arrow"), 0, 2, Vector3.ZERO)
	said.clear()
	shoot(items, slot, 1200, Vector3(0.0, 0.2, -1.0))
	check(items._arrows.size() == 1 and arrows(items, "fibre_arrow") == 1 and not said.has(items._bow.cfg["say_no_ammo"]), "fibre arrows shoot (they were missing from the ammo list: the bow 'did not work at all')")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 3, Vector3.ZERO)
	shoot(items, slot, 1200, Vector3(0.0, 0.2, -1.0), items.table.number_of("fibre_arrow"))
	check(arrows(items, "fibre_arrow") == 0 and arrows(items, "stone_arrow") == 3, "the bow loaded with fiber arrows shoots a fiber arrow, though stone comes first in the list")
	shoot(items, slot, 1200, Vector3(0.0, 0.2, -1.0), items.table.number_of("fibre_arrow"))
	check(arrows(items, "stone_arrow") == 2, "loaded arrows run out: the next ammo in the pack is shot")
	shoot(items, slot, 1200, Vector3(0.0, 0.2, -1.0), items.table.number_of("wooden_bow"))
	check(arrows(items, "stone_arrow") == 1, "a forged 'loaded' item that is not ammo is ignored")


# An arrow shot at a tree sticks in it (Dave 10 Nov 2026: "I just stood right infront of a tree and shot an arrow and it did not hit the tree or stick
# into it. there should be an arrow in that tree until I collect it or it fades out in 5 minutes"); the sway turns the whole view (BowAim.turn_of).
func tree_checks() -> void:
	# The trunk test: a level flight 1.5 m up meets a 0.3 m trunk 8 m ahead at its bark; passing beside it, over its top or after the segment misses.
	var trunk_foot: Vector3 = Vector3(0.0, 10.0, -8.0)
	var t: float = BowAim.segment_trunk(Vector3(0.0, 11.5, 0.0), Vector3(0.0, 11.5, -10.0), trunk_foot, 0.3, 12.0)
	check(absf(t - 0.77) < 0.001, "a level shot meets the trunk at its bark, 7.7 m out (%.3f)" % t)
	check(BowAim.segment_trunk(Vector3(1.0, 11.5, 0.0), Vector3(1.0, 11.5, -10.0), trunk_foot, 0.3, 12.0) < 0.0, "1 m to the side misses")
	check(BowAim.segment_trunk(Vector3(0.0, 23.0, 0.0), Vector3(0.0, 23.0, -10.0), trunk_foot, 0.3, 12.0) < 0.0, "over the top of a 12 m tree misses")
	check(BowAim.segment_trunk(Vector3(0.0, 11.5, 0.0), Vector3(0.0, 11.5, -5.0), trunk_foot, 0.3, 12.0) < 0.0, "a step that ends short of the trunk misses")

	# The server: a full draw at the trunk 8 m ahead (Dave stood right in front of it) leaves one arrow stuck at the bark, for 5 minutes.
	deer_at = Vector3(0.0, -100.0, 0.0)
	var items = make("user://test_bow_tree")
	items.trunks_near = func(point: Vector3, radius: float) -> Array:
		return [[trunk_foot, 0.3, 12.0]] if Vector2(point.x - trunk_foot.x, point.z - trunk_foot.z).length() <= radius else []
	items._bow.cfg["break_chance"] = {}   # every tip unbreakable here: the check is where it ends, not the luck of it
	items._bow.cfg["break_chance"]["stone"] = 0.0
	var bow_no: int = items.table.number_of("wooden_bow")
	items.action(1, Net.ACT_ADMIN_GIVE, bow_no, 0, 1, Vector3.ZERO)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 2, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(bow_no)
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	fly(items, 2.0)
	var stuck: Array = []

	for id in items._items:
		if items._items[id].has("tilt"):
			stuck.append(items._items[id])

	check(items._arrows.is_empty() and stuck.size() == 1, "the arrow stops in the trunk and stays there (%d stuck)" % stuck.size())

	if stuck.size() == 1:
		var at: Vector3 = stuck[0]["pos"]
		check(Vector2(at.x - trunk_foot.x, at.z - trunk_foot.z).length() < 0.31 and at.y > 11.0 and at.y < 12.0, "at the bark, about eye height (%s)" % str(at))
		check(is_equal_approx(float(stuck[0]["left"]), 300.0) and float(items._bow.cfg.get("stuck_s", 0.0)) == 300.0, "it stays 5 minutes unless picked up (bow.json stuck_s)")
		check(absf(float(stuck[0]["tilt"])) < 0.2 and absf(wrapf(float(stuck[0]["rot_y"]) - PI * 0.5, -PI, PI)) < 0.01, "it points along its flight (yaw %.2f, tilt %.2f)" % [float(stuck[0]["rot_y"]), float(stuck[0]["tilt"])])

	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	fly(items, 2.0)
	var stuck_now: int = 0

	for id in items._items:
		stuck_now += 1 if items._items[id].has("tilt") else 0

	check(stuck_now == 2, "a second arrow beside the first is its own stuck arrow, not a pile (%d)" % stuck_now)

	# A shot that does not stick (bow.json "bows" sticks false: the sling's stone) drops at the trunk's foot instead. The wooden bow stands in
	# for the sling here, since the Sling and Sling stone items come with Jamie's Part C rows.
	items._bow.cfg["bows"]["wooden_bow"]["sticks"] = false
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_arrow"), 0, 1, Vector3.ZERO)
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0))
	fly(items, 2.0)
	var at_foot: Array = []

	for id in items._items:
		if not items._items[id].has("tilt") and int(items._items[id].get("number", 0)) == items.table.number_of("stone_arrow"):
			at_foot.append(items._items[id])

	check(items._arrows.is_empty() and at_foot.size() == 1 and absf(float(at_foot[0]["pos"].y) - 10.0) < 0.3 and Vector2(at_foot[0]["pos"].x - trunk_foot.x, at_foot[0]["pos"].z - trunk_foot.z).length() < 0.6, "a shot that does not stick lies at the trunk's foot (%d)" % at_foot.size())
	items._bow.cfg["bows"]["wooden_bow"].erase("sticks")

	# The sling (item_system.md): drawn and loosed like a bow, its own ammo list, slower and shorter, never sticks, its own lines.
	var sling_cfg: Dictionary = BowAim.load_config()
	check(BowAim.shoots({"weapon_class": "sling"}) and BowAim.shoots({"weapon_class": "bow"}) and not BowAim.shoots({"weapon_class": "spear"}), "a sling shoots like a bow; a spear does not")
	check(BowAim.ammo_for(sling_cfg, "sling") == ["sling_stone"] and BowAim.ammo_for(sling_cfg, "wooden_bow") == sling_cfg["ammo"] and BowAim.ammo_for(sling_cfg, "wooden_longbow") == sling_cfg["ammo"], "the sling throws sling stones; the bows take the arrow list")
	check(not BowAim.sticks(sling_cfg, "sling") and BowAim.sticks(sling_cfg, "wooden_bow"), "a sling stone never sticks; an arrow does")
	var sling_bow = BowScript.new()
	check(not sling_bow.is_ammo("stone_arrow", "sling") and sling_bow.is_ammo("sling_stone", "sling") and sling_bow.is_ammo("stone_arrow", "wooden_bow"), "an arrow is no sling ammo")
	check(absf(sling_bow.speed(1.0, "sling") - 31.5) < 0.01 and is_equal_approx(sling_bow.range_m("sling"), 60.0), "a sling stone leaves at about 32 m/s and reaches 60 m")
	check(BowAim.say(sling_cfg, "sling", "say_no_ammo") == "You have no sling stones." and BowAim.say(sling_cfg, "wooden_bow", "say_no_ammo") == str(sling_cfg["say_no_ammo"]), "the sling says its own lines")
	check(float(sling_cfg["break_chance"].get("stone_shot", 1.0)) <= 0.1, "a sling stone seldom breaks")

	# The sway's turn of the view: turn_of undoes turned for small angles.
	var fwd: Vector3 = Vector3(0.0, 0.0, -1.0)
	var turn: Vector2 = BowAim.turn_of(BowAim.turned(fwd, Vector3.RIGHT, Vector3.UP, Vector2(0.8, -0.5)), fwd, Vector3.RIGHT, Vector3.UP)
	check(absf(turn.x - 0.8) < 0.01 and absf(turn.y + 0.5) < 0.01, "the view turns by the sway it is given (%s)" % str(turn))
	var cfg: Dictionary = BowAim.load_config()
	check(float(cfg["aim"]["wobble_max_deg"]) <= 1.5, "the sway is much less than the 4 degrees the cross moved (%.1f)" % float(cfg["aim"]["wobble_max_deg"]))


# The Fire arrow (Part C plan 6): Jamie's row is not in yet, so a stand-in copy of the stone arrow with "fire": true is used.
func fire_checks() -> void:
	var items = make("user://test_bow_fire")
	var cfg: Dictionary = items._bow.cfg["fire_arrow"]
	check(is_equal_approx(float(cfg["light_m"]), 3.0) and is_equal_approx(float(cfg["damage_mult"]), 1.5) and is_equal_approx(float(cfg["ignite_m"]), 0.6), "the fire arrow numbers are the plan's")
	check((items._bow.cfg["ammo"] as Array).has("fire_arrow"), "a bow takes the fire arrow")

	if not items.table.has_id("fire_arrow"):
		var row: Dictionary = items.table.entry("stone_arrow").duplicate()
		row["id"] = "fire_arrow"
		row["number"] = 99993
		row["name"] = "Fire arrow"
		row["fire"] = true
		items.table._by_id["fire_arrow"] = row
		items.table._by_number[99993] = row

	var fire_n: int = items.table.number_of("fire_arrow")
	var bow_no: int = items.table.number_of("wooden_bow")
	items.action(1, Net.ACT_ADMIN_GIVE, bow_no, 0, 1, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(bow_no)
	items.inventory_of(1).add(fire_n, 4)
	var noise: float = float(items._bow.cfg["noise_m"])

	# No flame near: it flies as a plain arrow.
	deer_at = Vector3(0.0, 10.0, -20.0)
	hits.clear()
	alarms.clear()
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0), fire_n)
	check(items._arrows.size() == 1 and not bool(items._arrows[0]["fire"]) and is_equal_approx(float(alarms[0][1]), noise), "with no flame near, a fire arrow flies unlit")
	fly(items, 2.0)
	var plain: float = float(hits[0]) if hits.size() > 0 else 0.0

	# A burning fire 2 m away lights it: half again the damage, twice the noise, and it is burnt up.
	var camp: int = items._next_id
	items._next_id += 1
	items._items[camp] = {"number": 1, "count": 1, "pos": Vector3(2.0, 10.0, 0.0), "left": 1.0e9, "fire": {"state": 1, "burn_left": 600.0, "covered": false}}
	items._lit_valid = false
	check(items._flame_near(Vector3(0.0, 10.0, 0.0), 3.0) and not items._flame_near(Vector3(0.0, 10.0, 10.0), 3.0), "a burning fire is a flame within 3 m, not 10 m off")
	hits.clear()
	alarms.clear()
	shoot(items, slot, 1200, Vector3(0.0, 0.0, -1.0), fire_n)
	check(items._arrows.size() == 1 and bool(items._arrows[0]["fire"]) and is_equal_approx(float(alarms[0][1]), noise * 2.0), "by a fire it is lit, and heard twice as far")
	fly(items, 2.0)
	check(hits.size() == 1 and plain > 0.0 and absf(float(hits[0]) / plain - 1.5) < 0.05, "a lit arrow does half again the damage, within 0.05: the first hit trains the hunting skill a hair (%.1f against %.1f)" % [float(hits[0]) if hits.size() > 0 else 0.0, plain])
	var lying: int = 0

	for id in items._items:
		lying += int(items._items[id].get("count", 1)) if int(items._items[id].get("number", 0)) == fire_n else 0

	deer_at = Vector3(0.0, -500.0, 0.0)
	shoot(items, slot, 1200, Vector3(0.0, 0.3, -1.0), fire_n)
	fly(items, 8.0)
	var after: int = 0

	for id in items._items:
		after += int(items._items[id].get("count", 1)) if int(items._items[id].get("number", 0)) == fire_n else 0

	check(after == lying, "a lit arrow is always burnt up: none lies where it fell")
	items._items.erase(camp)
	items._lit_valid = false

	# Where it comes down: a laid fire with wood, or an unlit torch post, within 0.6 m catches; one with no wood, or farther, does not.
	var laid: int = items._next_id
	items._items[laid] = {"number": 1, "count": 1, "pos": Vector3(50.0, 10.0, 0.0), "left": 1000.0, "fire": {"state": 9, "burn_left": 300.0, "covered": false}}
	items._items[laid + 1] = {"number": 1, "count": 1, "pos": Vector3(50.0, 10.0, 3.0), "left": 1000.0, "fire": {"state": 9, "burn_left": 300.0, "covered": false}}
	items._items[laid + 2] = {"number": 1, "count": 1, "pos": Vector3(60.0, 10.0, 0.0), "left": 1000.0, "fire": {"state": 9, "burn_left": 0.0, "covered": false}}
	items._next_id += 3
	check(items._arrow_ignite(Vector3(50.3, 10.0, 0.2)) == "fire" and ItemsScript.fire_is_lit(int(items._items[laid]["fire"]["state"])), "it lights a laid fire it falls beside")
	check(not ItemsScript.fire_is_lit(int(items._items[laid + 1]["fire"]["state"])), "but not one 3 m away")
	check(items._arrow_ignite(Vector3(60.0, 10.0, 0.0)) == "" and int(items._items[laid + 2]["fire"]["state"]) == 9, "a fire with no wood on it does not catch")
	items._structures["test_torch_post"] = {"kit": "test_torch_post_kit", "item": "chandelier", "state": 9905, "use": "light", "lights": true, "fuel": "stick", "fuel_days": 0.5, "rain_douses": true, "gap_exempt": true, "cap_per_chunk": 12}
	var post: int = items._next_id
	items._next_id += 1
	items._items[post] = {"number": items.table.number_of("chandelier"), "count": 1, "pos": Vector3(70.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "test_torch_post", "yaw": 0.0}}
	items.rain_now = func(): return 1.0
	check(items._arrow_ignite(Vector3(70.2, 10.0, 0.0)) == "" and not bool(items._items[post]["struct"].get("lit", false)), "in open rain a torch post does not catch")
	items.rain_now = func(): return 0.0
	check(items._arrow_ignite(Vector3(70.2, 10.0, 0.0)) == "light" and bool(items._items[post]["struct"]["lit"]) and float(items._items[post]["struct"]["fuel_left"]) > 0.0, "a dry torch post catches")
	check(items._flame_near(Vector3(71.0, 10.0, 0.0), 3.0), "and is then a flame to light the next arrow from")

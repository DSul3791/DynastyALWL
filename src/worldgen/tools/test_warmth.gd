extends SceneTree

# Warmth (protocol 36, data/items/warmth.json): cold lowers it, a fire or cover helps, cold costs health down to 1 and never
# further, messages do not flicker, older saves read warm.
#   godot --headless --path . --script res://src/worldgen/tools/test_warmth.gd

const Net := preload("res://src/stream/terrain_net.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var failures: int = 0
var weather: Dictionary = {"temp_c": 20.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
var said: Array = []
var sent: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir: String):
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(text)
	items.send_warmth = func(_p, pct): sent.append(pct)
	items.weather_now = func(): return weather
	items.setup(ItemTableScript.load_default(), dir)
	items._hints_loaded = true   # the hints talk through the same notice line this test watches
	items._hints = []
	items._warmth_cfg["bare_comfort_c"] = items._warmth_cfg["comfort_c"]   # these checks are for the base rules; the bare-skin rule has its own block
	return items


# Game seconds, one tick each. The client is heard from all the while, as a connected one is (it reports its position several times a
# second): the server parks a player it has not heard from for ABSENT_MS of real time, and on a slow machine this test's 11,000 ticks
# take longer than that (Lane A 25 Nov 2026: 8 checks failed with the player parked out of the world).
func run(items, seconds: int) -> void:
	for n in seconds:
		items._heard_ms[1] = Time.get_ticks_msec()
		items.tick(1.0)


func _init() -> void:
	var dir: String = "user://test_warmth"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = make(dir)
	items.peer_connected_hello(1, "warm-key-00001")
	items.report_position(1, Vector3(10.0, 0.0, 10.0))
	check(float(items.vitals_of(1)["warmth"]) == 100.0 and sent.back() == 100, "a new character is warm and the client is told")
	run(items, 120)
	check(float(items.vitals_of(1)["warmth"]) > 99.0, "a mild day leaves warmth alone")

	# Bare skin (Dave 14 Dec 2026: almost naked in winter, body still 36 C): a starter winter day (9 C, still air) cools an undressed body
	# well below a dressed one, without reaching the cold message level.
	var bare_c: float = float(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/warmth.json"))["bare_comfort_c"])
	items._warmth_cfg["bare_comfort_c"] = bare_c
	weather = {"temp_c": 9.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
	var bare_target: float = items.warmth_target(1)
	items.insulation_of = func(_p): return 0.85
	var dressed_target: float = items.warmth_target(1)
	items.insulation_of = Callable()
	check(bare_target < 60.0 and bare_target > 40.0, "undressed on a 9 C winter day the body heads for the cold side (%.0f)" % bare_target)
	check(dressed_target > 90.0, "fully dressed it stays warm (%.0f)" % dressed_target)
	items._warmth_cfg["bare_comfort_c"] = items._warmth_cfg["comfort_c"]
	items._warmth_cfg["winter_chill"] = {}   # these checks compare a bare body in hard cold; the winter chill would hold both sides at its floor (checked in test_warmth)
	weather = {"temp_c": 20.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}

	weather = {"temp_c": -3.0, "wind": 0.6, "rain": 0.0, "snow": 0.0}
	check(items.warmth_target(1) < 30.0, "a cold windy day aims low (%.0f)" % items.warmth_target(1))
	run(items, 400)
	var w: float = float(items.vitals_of(1)["warmth"])
	check(w < 70.0 and w > 40.0 and said.is_empty(), "warmth falls over game hours, not at once (%.0f)" % w)
	run(items, 400)
	check(said.has("You are getting cold"), "the cold message shows once")
	check(said.count("You are getting cold") == 1, "and only once")

	weather = {"temp_c": -13.0, "wind": 0.6, "rain": 0.0, "snow": 0.4}   # an arctic winter snowfall
	run(items, 1500)
	check(float(items.vitals_of(1)["health"]) < 100.0 and float(items.vitals_of(1)["health"]) >= 1.0, "deep cold costs health")
	check(said.has("You are freezing"), "the freezing message shows")

	run(items, 9000)
	check(float(items.vitals_of(1)["health"]) == 1.0, "cold stops at 1 health (like hunger)")

	# Wet clothes (Dave 5 Nov rain card; Dave 25 Dec 2026: slowly in the open with no rain, faster under a tree or roof, fast by a fire).
	weather = {"temp_c": -3.0, "wind": 0.6, "rain": 0.0, "snow": 0.0}
	check(float(items._soak.get(1, 0.0)) > 0.7, "the snowfall soaked them (%.2f)" % float(items._soak.get(1, 0.0)))
	var wet_target: float = items.warmth_target(1)
	var wet_before: float = float(items._soak[1])
	items._update_soak(1, 900.0)
	check(float(items._soak[1]) < wet_before and float(items._soak[1]) > wet_before - 0.3, "in the open with the snow stopped they dry slowly (R-SURV-DRY-OPEN; %.2f to %.2f)" % [wet_before, float(items._soak[1])])
	items._soak[1] = 0.0
	check(items.warmth_target(1) > wet_target, "dry is warmer than wet (%.0f dry, %.0f wet)" % [items.warmth_target(1), wet_target])
	items._soak[1] = 1.0
	items.cover_at = func(_p): return 1.0
	items._update_soak(1, 1800.0)
	var under_tree: float = float(items._soak[1])
	items.cover_at = Callable()
	items._soak[1] = 1.0
	items._items[778] = {"number": 1, "count": 1, "pos": Vector3(11.0, 0.0, 10.0), "left": 1.0e9, "fire": {"state": 1, "burn_left": 1000.0, "covered": false, "recheck": 0.0}}
	items._update_soak(1, 1800.0)
	var by_fire: float = float(items._soak[1])
	items._items.erase(778)
	check(under_tree < 1.0 and by_fire < under_tree, "a tree dries slowly, a fire fast (%.2f under a tree, %.2f by a fire after half an hour)" % [under_tree, by_fire])
	weather = {"temp_c": -3.0, "wind": 0.6, "rain": 0.8, "snow": 0.0}
	items._soak[1] = 0.0
	items._update_soak(1, 900.0)
	check(float(items._soak[1]) > 0.5, "rain in the open soaks them within a quarter hour (%.2f)" % float(items._soak[1]))
	items._soak[1] = 0.0   # the cover and fire checks below are for a dry body

	# Cover and a fire, on an ordinary cold day.
	weather = {"temp_c": -3.0, "wind": 0.6, "rain": 0.0, "snow": 0.0}
	var open_target: float = items.warmth_target(1)
	items.cover_at = func(_p): return 2.0
	check(items.warmth_target(1) > 25.0 and items.warmth_target(1) > open_target, "a built roof cuts the wind (%.0f)" % items.warmth_target(1))
	items.cover_at = func(_p): return 1.0
	check(is_equal_approx(items.warmth_target(1), open_target), "a tree crown does not (Dave 24 Oct: canopy is rain and sun cover only)")

	# QA #176 (Dave 18 Dec 2026, R-SURV-SHELTER-WARMTH): a roof and walls all round cut the cold; in hard cold a fire in the room is what makes it
	# safe. Eight 2 m wall pieces make a 4 x 4 m room round the player at (10, 10).
	items.cover_at = func(_p): return 2.0
	weather = {"temp_c": -30.0, "wind": 0.6, "rain": 0.0, "snow": 0.0}
	var roof_only: float = items.warmth_target(1)
	var wall_ids: Array = []
	items._sync_grid = {}   # the wall rows are found by the full scan (_ids_near with no grid)

	for n in 8:
		var side: bool = n >= 4
		var along: float = -1.0 if n % 2 == 0 else 1.0
		var across: float = -2.0 if floori(n / 2.0) % 2 == 0 else 2.0
		var at: Vector3 = Vector3(10.0 + (across if side else along), 0.0, 10.0 + (along if side else across))
		items._items[900 + n] = {"number": 1, "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": "wall_section", "yaw": 90.0 if side else 0.0}}
		wall_ids.append(900 + n)

	items._walled_cache.clear()   # the room trace is kept 2 s per player; the walls went up just now
	var walled: float = items.warmth_target(1)
	check(walled > roof_only, "walls all round cut the cold more than a roof alone (%.0f walled, %.0f roof only)" % [walled, roof_only])
	check(walled < 40.0, "in hard cold the building alone is not enough (%.0f)" % walled)
	items._items[779] = {"number": 1, "count": 1, "pos": Vector3(11.5, 0.0, 11.5), "left": 1.0e9, "fire": {"state": 1, "burn_left": 1000.0, "covered": true, "recheck": 0.0}}
	check(items.warmth_target(1) >= 99.0, "a fire in the closed room keeps them safe and comfortable (%.0f)" % items.warmth_target(1))
	items._items.erase(wall_ids[5])
	items._walled_cache.clear()
	check(items.warmth_target(1) < 99.0, "with a wall piece missing the room fire is only a fire (%.0f)" % items.warmth_target(1))
	items._items.erase(779)

	for id in wall_ids:
		items._items.erase(id)

	weather = {"temp_c": -3.0, "wind": 0.6, "rain": 0.0, "snow": 0.0}
	items.cover_at = Callable()
	items._items[777] = {"number": 1, "count": 1, "pos": Vector3(11.0, 0.0, 10.0), "left": 1.0e9, "fire": {"state": 1, "burn_left": 1000.0, "covered": false, "recheck": 0.0}}
	check(items.warmth_target(1) > 60.0, "a lit fire warms (%.0f)" % items.warmth_target(1))
	said.clear()
	items._vitals["warm-key-00001"]["health"] = 50.0
	run(items, 120)
	check(float(items.vitals_of(1)["warmth"]) > 55.0, "warmth climbs back by the fire, faster than it fell (%.0f)" % float(items.vitals_of(1)["warmth"]))
	check(said.has("You feel warm again"), "the warm message shows once warm again")

	# Clothes: the insulation hook.
	items._items.erase(777)
	items.insulation_of = func(_p): return 0.5
	check(items.warmth_target(1) > 50.0, "insulation lifts the target (%.0f)" % items.warmth_target(1))

	# Swimming follows the water temperature: warm lake fine, a cold day's water is dangerous.
	items.insulation_of = Callable()
	items._swimming[1] = true
	weather = {"temp_c": 26.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
	var warm_swim: float = items.warmth_target(1)
	weather = {"temp_c": 10.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
	var cold_swim: float = items.warmth_target(1)
	items._cave_pool[1] = true
	weather = {"temp_c": 26.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
	var pool_swim: float = items.warmth_target(1)
	items._cave_pool.erase(1)
	weather = {"temp_c": 10.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}   # the cloak checks below expect this cold day
	check(pool_swim < 10.0 and pool_swim < warm_swim, "a spring cave pool is icy even on a warm day (%.0f)" % pool_swim)
	items._swimming.erase(1)
	check(warm_swim > 65.0 and cold_swim < 40.0, "swimming cold follows water temperature (%.0f warm, %.0f cold)" % [warm_swim, cold_swim])

	# Worn clothes through the real actions: a cloak keeps heat, swapping returns the old piece, a pack lifts the carry limit.
	items.insulation_of = Callable()
	var bare: float = items.warmth_target(1)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("grass_cloak"), 0, 1, Vector3.ZERO)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("hide_cloak"), 0, 1, Vector3.ZERO)
	var inv = items.inventory_of(1)
	items.action(1, Net.ACT_WEAR, inv.numbers.find(items.table.number_of("grass_cloak")), 0, 0, Vector3.ZERO)
	check(items.worn_of(1)[6] == items.table.number_of("grass_cloak") and items.warmth_target(1) > bare, "a worn cloak lifts the warmth target")
	var grass: float = items.warmth_target(1)
	items.action(1, Net.ACT_WEAR, inv.numbers.find(items.table.number_of("hide_cloak")), 0, 0, Vector3.ZERO)
	check(items.warmth_target(1) > grass and inv.count_of(items.table.number_of("grass_cloak")) == 1, "a better cloak replaces it and the old one returns to the pack")
	var kg_before: float = items._carry_body(1)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("simple_backpack"), 0, 1, Vector3.ZERO)
	items.action(1, Net.ACT_WEAR, inv.numbers.find(items.table.number_of("simple_backpack")), 0, 0, Vector3.ZERO)
	check(is_equal_approx(items._carry_body(1), kg_before + 5.0 / 0.7) and items.worn_of(1)[5] == items.table.number_of("simple_backpack"), "a worn Simple - Backpack spreads the load: the carry limit rises by its 5 kg (DESIGN-001; Dave 15 Nov 2026)")
	items.action(1, Net.ACT_UNWEAR, 6, 0, 0, Vector3.ZERO)   # the cloak is in the body's outer layer (worn position 6, #921, protocol 107)
	check(items.worn_of(1)[6] == 0 and inv.count_of(items.table.number_of("hide_cloak")) == 1, "taking a piece off returns it to the pack")
	items._dirty = true
	items.save()
	var reloaded = make(dir)
	check(reloaded.worn_of(1).size() == reloaded._worn_places().size(), "worn list has one entry per worn position")
	items.insulation_of = func(_p): return 0.5

	# Respawn resets it; old saves read warm.
	check(float(items._new_vitals()["warmth"]) == 100.0, "a new life starts warm")
	items._dirty = true
	items.save()
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/vitals.json"))
	raw["players"]["warm-key-00001"].erase("warmth")
	var out: FileAccess = FileAccess.open(dir + "/vitals.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(raw))
	out.close()
	var again = make(dir)
	again.peer_connected_hello(1, "warm-key-00001")
	check(float(again.vitals_of(1)["warmth"]) == 100.0, "an older save without warmth reads warm")

	_hot_ground_checks(again)
	_winter_chill_checks(again)
	_cold_hunger_checks(again)
	print("warmth tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Hot ground (coordinator decision, 19 Dec 2026, TODO Other work 15): hot desert sand on a hot day dries you faster; a cactus pricks, never below the floor.
func _hot_ground_checks(items) -> void:
	items.report_position(1, Vector3(10.0, 0.0, 10.0))
	var cfg: Dictionary = items._warmth_cfg["hot_ground"]
	items._zone_sent[1] = 2   # hot desert
	items._feels_c[1] = 35.0
	check(is_equal_approx(items._hot_sand_x(1), float(cfg["sand_thirst_x"])), "hot desert sand on a hot day: thirst x%.2f" % items._hot_sand_x(1))
	items._feels_c[1] = 22.0
	check(items._hot_sand_x(1) == 1.0, "a mild day on the sand: no change")
	items._feels_c[1] = 35.0
	items._zone_sent[1] = 8
	check(items._hot_sand_x(1) == 1.0, "a hot day off the sand: no change")
	items._zone_sent[1] = 2
	var v: Dictionary = items._vitals["warm-key-00001"]
	v["health"] = 50.0
	items.flora_near = func(names, _at, _r): return (names as Array).has("cactus")
	items._cactus_tick(1, v, float(cfg["prick_every_s"]) + 0.1)
	check(is_equal_approx(float(v["health"]), 50.0 - float(cfg["prick_hp"])), "beside a cactus: a prick (%.1f)" % float(v["health"]))
	v["health"] = float(cfg["prick_floor_hp"]) + 0.5
	items._cactus_tick(1, v, float(cfg["prick_every_s"]) + 0.1)
	check(is_equal_approx(float(v["health"]), float(cfg["prick_floor_hp"])), "never below the floor (%.1f)" % float(v["health"]))
	v["health"] = 50.0
	items._cactus_seen.clear()
	items.flora_near = func(_names, _at, _r): return false
	items._cactus_tick(1, v, 10.0)
	check(float(v["health"]) == 50.0, "no cactus near: no prick")
	items.flora_near = Callable()


func _winter_chill_checks(items) -> void:
	var cfg: Dictionary = items._warmth_cfg["winter_chill"]
	var line: float = float(items._warmth_cfg["cold_hunger"]["winter_insulation"])
	check(items.winter_chill_x(0.3, float(cfg["from_c"]) + 1.0) == 1.0, "mild air: no winter chill")
	check(items.winter_chill_x(line, -10.0) == 1.0, "good winter clothing: no winter chill")
	check(is_equal_approx(items.winter_chill_x(0.0, float(cfg["full_c"]) - 1.0), float(cfg["max_x"])), "bare in winter cold: the whole chill")
	var light: float = items.winter_chill_x(line * 0.5, float(cfg["full_c"]) - 1.0)
	check(light > 1.0 and light < float(cfg["max_x"]), "half-dressed: part of it (x%.2f)" % light)

	# Through the target: light clothes in still air at -3 C now reach the getting-cold line; winter clothes do not.
	weather = {"temp_c": -3.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
	items.insulation_of = func(_p): return 0.3
	var light_target: float = items.warmth_target(1)
	items.insulation_of = func(_p): return line
	var winter_target: float = items.warmth_target(1)
	items.insulation_of = Callable()
	check(light_target < float(items._warmth_cfg["cold_at"]), "light clothes on a -3 C winter day head for the cold (%.0f)" % light_target)
	check(winter_target > float(items._warmth_cfg["cold_clear"]), "winter clothes keep warm there (%.0f)" % winter_target)
	items.insulation_of = func(_p): return 0.0
	var bare_target: float = items.warmth_target(1)
	items.insulation_of = Callable()
	check(is_equal_approx(bare_target, float(cfg["floor_warmth"])), "bare there: the chill alone stops at its floor, not 0 (%.0f)" % bare_target)
	weather = {"temp_c": -20.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}
	items.insulation_of = func(_p): return 0.0
	var deep_target: float = items.warmth_target(1)
	items.insulation_of = Callable()
	check(deep_target < float(cfg["floor_warmth"]), "bare in deep cold the old rule still goes under the floor (%.0f)" % deep_target)
	weather = {"temp_c": 20.0, "wind": 0.0, "rain": 0.0, "snow": 0.0}


# R-SURV-COLD-HUNGER (Dave 22 Dec 2026): food drops a little faster in the cold, unless the outfit is good winter clothing (warmth.json cold_hunger).
func _cold_hunger_checks(items) -> void:
	var cfg: Dictionary = items._warmth_cfg["cold_hunger"]
	var top: float = float(cfg["max_x"])
	var v: Dictionary = {"warmth": 100.0}
	items.insulation_of = func(_p): return 0.3
	check(items.cold_hunger_x(1, v) == 1.0, "warm: food at the usual rate")
	v["warmth"] = float(items._warmth_cfg["cold_at"])
	check(is_equal_approx(items.cold_hunger_x(1, v), top), "getting cold in light clothes: food x%.2f" % items.cold_hunger_x(1, v))
	v["warmth"] = 70.0
	var half: float = items.cold_hunger_x(1, v)
	check(half > 1.0 and half < top, "a little cold: a little faster (x%.2f)" % half)
	items.insulation_of = func(_p): return float(cfg["winter_insulation"])
	v["warmth"] = float(items._warmth_cfg["cold_at"])
	check(items.cold_hunger_x(1, v) == 1.0, "good winter clothing: food at the usual rate in the cold")
	items.insulation_of = Callable()

	# Through the vitals tick: the same game time in the cold burns more food than in the warm.
	var vit: Dictionary = items._vitals["warm-key-00001"]
	var fed_from: float = 1500.0
	vit["fed"] = fed_from
	vit["warmth"] = 100.0
	items._vitals_tick(60.0, [1])
	var warm_burn: float = fed_from - float(vit["fed"])
	vit["fed"] = fed_from
	vit["warmth"] = float(items._warmth_cfg["cold_at"])
	items.insulation_of = func(_p): return 0.3
	items._vitals_tick(60.0, [1])
	items.insulation_of = Callable()
	var cold_burn: float = fed_from - float(vit["fed"])
	check(warm_burn > 0.0 and cold_burn > warm_burn * 1.1, "the cold burns more food in the same time (%.1f against %.1f kcal)" % [cold_burn, warm_burn])

